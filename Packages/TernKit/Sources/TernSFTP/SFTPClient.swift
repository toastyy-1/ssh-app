import Foundation
import TernCore

/// Works with files on the server through one SFTP channel.
///
/// Safe for concurrent use: requests can overlap on one channel. Each function stops soon after its task is cancelled,
/// and then throws `SFTPError.cancelled`. All errors are of the type ``SFTPError``.
public actor SFTPClient {
    let connection: SFTPConnection

    /// Starts the protocol on a channel. The client owns the channel after this call.
    public init(channel: any ByteStreamChannel) async throws {
        connection = try await SFTPConnection.open(channel)
    }

    /// Stops all requests with `.connectionClosed`.
    public func close() async {
        await connection.close()
    }

    // MARK: Information

    /// The folder where the server starts, usually the home folder of the user.
    public func home() async throws -> String {
        RemotePath.text(try await realPath(Array(".".utf8)))
    }

    /// The content of a folder in the order of the server, without `.` and `..`.
    public func list(_ path: String) async throws -> [RemoteFile] {
        let folder = try await absolute(path)
        do {
            return try await entries(of: folder).map {
                RemoteFile(
                    path: RemotePath.join(folder, $0.name), attributes: $0.attributes, longName: $0.longName
                )
            }
        } catch SFTPError.notFound {
            // OpenSSH gives the same answer for a path that is not a folder. The user needs to see the difference.
            _ = try await attributes(folder, followsLinks: true)
            throw SFTPError.notADirectory
        }
    }

    /// Information about one file. If `followsLinks` is true, it is about the target of a link.
    public func info(_ path: String, followsLinks: Bool) async throws -> RemoteFile {
        let path = try await absolute(path)
        return RemoteFile(path: path, attributes: try await attributes(path, followsLinks: followsLinks))
    }

    /// The text in a symbolic link. It can be a relative path, and the target does not have to exist.
    public func linkTarget(_ path: String) async throws -> String {
        RemotePath.text(try await singleName(.readlink, RemotePath.bytes(path)))
    }

    // MARK: Changes

    public func createDirectory(_ path: String) async throws {
        let path = try RemotePath.bytes(path)
        try await checkIsFree(path)
        try await perform(.mkdir) {
            $0.append(path)
            $0.append(Attributes())
        }
    }

    /// Never replaces an existing file.
    public func rename(_ from: String, to: String) async throws {
        let (from, to) = (try RemotePath.bytes(from), try RemotePath.bytes(to))
        // OpenSSH refuses to replace a file, but this is not a rule of the protocol.
        try await checkIsFree(to)
        try await perform(.rename) {
            $0.append(from)
            $0.append(to)
        }
    }

    /// Changes the lower 12 bits of the mode. For a link, this changes its target.
    public func setPermissions(_ permissions: UInt16, at path: String) async throws {
        let path = try RemotePath.bytes(path)
        try await perform(.setstat) {
            $0.append(path)
            $0.append(Attributes(permissions: UInt32(permissions & 0o7777)))
        }
    }

    // MARK: Delete

    /// Deletes a file, a link (not its target), or a folder with its content.
    ///
    /// Links are never followed. The protocol has no request that makes this completely safe: another user of the
    /// *server* who can write in the folder could replace a folder with a link in the short time between the check and
    /// the delete request. `rm -r` through a path has the same limit.
    public func delete(_ file: RemoteFile) async throws {
        let path = try await absolute(file.path)
        let name = RemotePath.lastComponent(path)
        guard RemotePath.isComponent(name) else { throw SFTPError.failure("Tern does not delete this folder.") }
        // From here, no part of the path before the last one is a link.
        let target = RemotePath.join(try await realPath(RemotePath.parent(path)), name)

        let isFolder = try await attributes(target, followsLinks: false).kind() == .directory
        // The user agreed to delete one file. Do not delete a complete folder that is there now.
        guard isFolder == (file.kind == .directory) else {
            throw SFTPError.failure("This item changed on the server. Load the folder again.")
        }
        if isFolder {
            try await deleteFolder(target)
        } else {
            try await perform(.remove) { $0.append(target) }
        }
    }

    /// `path` must not contain links.
    private func deleteFolder(_ path: [UInt8]) async throws {
        // Linux permits 4096 bytes. A hostile server could send folders in folders without an end.
        guard path.count <= 16384 else { throw SFTPError.failure("The folders are too deep.") }
        let entries = try await entries(of: path, mustBeRealPath: true)

        // One request after the other would need minutes for a folder with thousands of files.
        try await withThrowingTaskGroup(of: Void.self) { group in
            var files = entries.filter { $0.attributes.kind(longName: $0.longName) != .directory }.makeIterator()
            func removeNext() {
                guard let file = files.next().map({ RemotePath.join(path, $0.name) }) else { return }
                group.addTask {
                    do {
                        try await self.perform(.remove) { $0.append(file) }
                    } catch SFTPError.notFound {
                        // Somebody else deleted it. That is what the user wants.
                    }
                }
            }
            for _ in 0..<16 { removeNext() }
            while try await group.next() != nil { removeNext() }
        }
        for folder in entries where folder.attributes.kind(longName: folder.longName) == .directory {
            try await deleteFolder(RemotePath.join(path, folder.name))
        }
        try await perform(.rmdir) { $0.append(path) }
    }

    // MARK: Requests

    /// Sends a request whose reply is only a status.
    func perform(_ type: PacketType, _ content: @Sendable (inout PacketWriter) -> Void) async throws {
        try await connection.request(type, content) { reply in
            if case .status(let status) = reply, status.code == Reply.Status.ok { () } else { nil }
        }
    }

    /// Does not follow links in the last component if `followsLinks` is false.
    func attributes(_ path: [UInt8], followsLinks: Bool) async throws -> Attributes {
        try await connection.request(followsLinks ? .stat : .lstat, { $0.append(path) }) { reply in
            if case .attributes(let attributes) = reply { attributes } else { nil }
        }
    }

    func open(_ path: [UInt8], _ flags: OpenFlags, _ attributes: Attributes = Attributes()) async throws -> [UInt8] {
        try await handle(.open) {
            $0.append(path)
            $0.append(flags.rawValue)
            $0.append(attributes)
        }
    }

    private func handle(
        _ type: PacketType, _ content: @Sendable (inout PacketWriter) -> Void
    ) async throws -> [UInt8] {
        try await connection.request(type, content) { reply in
            if case .handle(let handle) = reply { handle } else { nil }
        }
    }

    func realPath(_ path: [UInt8]) async throws -> [UInt8] {
        let result = try await singleName(.realpath, path)
        guard result.first == UInt8(ascii: "/"), !result.contains(0) else {
            throw SFTPError.failure("The server sent a path that is not valid.")
        }
        return result
    }

    private func singleName(_ type: PacketType, _ path: [UInt8]) async throws -> [UInt8] {
        try await connection.request(type, { $0.append(path) }) { reply in
            if case .names(let names) = reply, names.count == 1 { names[0].name } else { nil }
        }
    }

    private func absolute(_ path: String) async throws -> [UInt8] {
        let path = try RemotePath.bytes(path)
        return path.first == UInt8(ascii: "/") ? path : RemotePath.join(try await realPath(Array(".".utf8)), path)
    }

    /// Nil if there is nothing with this name. Does not follow a link.
    func attributesIfExists(_ path: [UInt8]) async throws -> Attributes? {
        do {
            return try await attributes(path, followsLinks: false)
        } catch SFTPError.notFound {
            return nil
        }
    }

    private func checkIsFree(_ path: [UInt8]) async throws {
        guard try await attributesIfExists(path) == nil else {
            throw SFTPError.failure("There is already an item with this name.")
        }
    }

    /// If `mustBeRealPath` is true, this fails if a part of the path is a link.
    private func entries(of folder: [UInt8], mustBeRealPath: Bool = false) async throws -> [Reply.Name] {
        let handle = try await handle(.opendir) { $0.append(folder) }
        do {
            // Check after the server opened the folder, because it could be replaced before.
            if mustBeRealPath, try await realPath(folder) != folder {
                throw SFTPError.failure("This item changed on the server. Load the folder again.")
            }
            var result: [Reply.Name] = []
            var size = 0
            while true {
                let names = try await connection.request(.readdir, { $0.append(handle) }) { reply -> [Reply.Name]? in
                    switch reply {
                    case .names(let names): names
                    case .status(let status) where status.code == Reply.Status.endOfFile: []
                    default: nil
                    }
                }
                if names.isEmpty { break }
                size += names.reduce(0) { $0 + $1.name.count + $1.longName.count + 64 }
                // More than 100 000 usual files. A hostile server could send names without an end.
                guard size <= 32 * 1024 * 1024 else { throw SFTPError.tooLarge }
                result += names.filter { RemotePath.isComponent($0.name) }
            }
            await connection.closeInBackground(handle)
            return result
        } catch {
            await connection.closeInBackground(handle)
            throw error
        }
    }
}

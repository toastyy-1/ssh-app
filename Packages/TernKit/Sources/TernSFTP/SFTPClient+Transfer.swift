import Foundation
import TernCore

extension SFTPClient {
    /// Each server must accept this size (section 3 of the protocol draft).
    private static let blockSize = 32 * 1024
    /// One block for each request would be slow on a mobile network: with a delay of 100 ms, only 320 KB per second.
    private static let maximumRequests = 32

    // MARK: Read

    /// Reads a small file into memory. Throws `.tooLarge` if the file has more than `limit` bytes.
    public func read(_ path: String, limit: Int) async throws -> Data {
        let (handle, size) = try await openForReading(RemotePath.bytes(path))
        do {
            guard size ?? 0 <= UInt64(max(0, limit)) else { throw SFTPError.tooLarge }
            var data = Data()
            // The size can be wrong, so count the real bytes too.
            try await readAll(handle, expectedSize: size) { block in
                data.append(contentsOf: block)
                guard data.count <= limit else { throw SFTPError.tooLarge }
            }
            await connection.closeInBackground(handle)
            return data
        } catch {
            await connection.closeInBackground(handle)
            throw error
        }
    }

    /// Copies a remote file to this device. An existing local file is replaced, but only when all data is here.
    ///
    /// `progress` gets the number of bytes and the expected total, or nil if the server does not know the total.
    public func download(
        _ path: String, to local: URL, progress: @Sendable @escaping (UInt64, UInt64?) -> Void
    ) async throws {
        let (handle, size) = try await openForReading(RemotePath.bytes(path))
        do {
            let file = try PartialLocalFile(for: local)
            do {
                var count: UInt64 = 0
                progress(0, size)
                try await readAll(handle, expectedSize: size) { block in
                    try file.write(block)
                    count += UInt64(block.count)
                    // A file that grows can become larger than the expected size.
                    progress(count, size.flatMap { $0 >= count ? $0 : nil })
                }
                try file.finish()
            } catch {
                file.discard()
                throw error
            }
            await connection.closeInBackground(handle)
        } catch {
            await connection.closeInBackground(handle)
            throw error
        }
    }

    /// The size is nil if the server does not know it. Files in `/proc` have size 0 but contain data.
    private func openForReading(_ path: [UInt8]) async throws -> (handle: [UInt8], size: UInt64?) {
        // OpenSSH handles one request at a time. If it opens a pipe, it waits for a writer, and nothing works after
        // that. So look at the type first.
        let attributes = try await attributes(path, followsLinks: true)
        guard attributes.canBeRegularFile else { throw SFTPError.failure("This item is not a file.") }
        return (try await open(path, .read), attributes.size == 0 ? nil : attributes.size)
    }

    /// Reads to the end of the file and gives the blocks in the correct order.
    private func readAll(
        _ handle: [UInt8], expectedSize: UInt64?, _ body: ([UInt8]) throws -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: (offset: UInt64, bytes: [UInt8]).self) { group in
            let blockSize = UInt64(Self.blockSize)
            var early: [UInt64: [UInt8]] = [:]
            var position: UInt64 = 0
            var nextOffset: UInt64 = 0
            while true {
                // Blocks that wait for an earlier block count too, so the memory use has a limit. After the expected
                // end, ask only for one block at a time.
                while true {
                    let limit = nextOffset < expectedSize ?? 0 ? Self.maximumRequests : 1
                    guard (nextOffset - position) / blockSize < limit else { break }
                    let offset = nextOffset
                    group.addTask { (offset, try await self.readBlock(handle, at: offset)) }
                    nextOffset += blockSize
                }
                guard let block = try await group.next() else { return }
                early[block.offset] = block.bytes
                while let bytes = early.removeValue(forKey: position) {
                    if !bytes.isEmpty { try body(bytes) }
                    if bytes.count < Self.blockSize {
                        // The end of the file. Later blocks are not interesting, also if they contain new data.
                        group.cancelAll()
                        guard !Task.isCancelled else { throw SFTPError.cancelled }
                        return
                    }
                    position += blockSize
                }
            }
        }
    }

    /// Gives less than a full block only at the end of the file. The server can send less for one request.
    private func readBlock(_ handle: [UInt8], at offset: UInt64) async throws -> [UInt8] {
        var block: [UInt8] = []
        while block.count < Self.blockSize {
            let (start, count) = (offset + UInt64(block.count), Self.blockSize - block.count)
            let bytes = try await connection.request(
                .read,
                {
                    $0.append(handle)
                    $0.append(start)
                    $0.append(UInt32(count))
                },
                read: { reply -> [UInt8]? in
                    switch reply {
                    case .data(let bytes) where (1...count).contains(bytes.count): bytes
                    case .status(let status) where status.code == Reply.Status.endOfFile: []
                    default: nil
                    }
                }
            )
            if bytes.isEmpty { break }
            block += bytes
        }
        return block
    }

    // MARK: Write

    /// Writes a small file. The old content stays until the new content is complete on the server.
    ///
    /// See ``upload(_:to:progress:)`` for the details.
    public func write(_ data: Data, to path: String) async throws {
        var rest = data[...]
        try await replace(RemotePath.bytes(path)) {
            defer { rest = rest.dropFirst(Self.blockSize) }
            return rest.isEmpty ? nil : Array(rest.prefix(Self.blockSize))
        } progress: { _ in
        }
    }

    /// Copies a local file to the server.
    ///
    /// The data goes to a temporary file in the same folder, which then gets the final name. A lost connection thus
    /// never leaves half a file under the final name. If a file is replaced, its owner, group and permissions stay the
    /// same. If this is not possible, the function throws and the old file does not change. Hard links and extended
    /// attributes are not kept. If `path` is a link, its target is replaced and the link stays.
    public func upload(
        _ local: URL, to path: String, progress: @Sendable @escaping (UInt64, UInt64?) -> Void
    ) async throws {
        let source = try LocalSource(local)
        defer { source.close() }
        progress(0, source.size)
        try await replace(RemotePath.bytes(path)) {
            try source.next(Self.blockSize)
        } progress: { count in
            progress(count, source.size >= count ? source.size : nil)
        }
    }

    private struct Target {
        var path: [UInt8]
        /// Nil if there is no file.
        var existing: Attributes?
    }

    private func replace(
        _ path: [UInt8], next: () throws -> [UInt8]?, progress: (UInt64) -> Void
    ) async throws {
        let target = try await target(for: path)
        let temporary = Self.temporaryPath(nextTo: target.path)
        do {
            // For a new file, the server chooses the permissions. The copy of an existing file is private first.
            let handle = try await open(
                temporary, [.write, .create, .exclusive], Attributes(permissions: target.existing.map { _ in 0o600 })
            )
            do {
                if let existing = target.existing { try await copyOwner(of: existing, to: handle) }
                try await writeAll(handle, next: next, progress: progress)
                // After the data, because a change of owner or content clears the setuid bit.
                if let permissions = target.existing?.permissions {
                    try await perform(.fsetstat) {
                        $0.append(handle)
                        $0.append(Attributes(permissions: permissions & 0o7777))
                    }
                }
                if await connection.supports("fsync@openssh.com") {
                    try await perform(.extended) {
                        $0.append("fsync@openssh.com")
                        $0.append(handle)
                    }
                }
            } catch {
                await connection.closeInBackground(handle)
                throw error
            }
            // Some file systems report a write error only here. A cancellation must not remove this request from the
            // queue, because then the file stays open.
            try await Task { try await self.perform(.close) { $0.append(handle) } }.value
            guard !Task.isCancelled else { throw SFTPError.cancelled }
            // From here, a cancellation must not stop the work between two steps.
            try await Task { try await self.commit(temporary, to: target) }.value
        } catch {
            // The task can be cancelled already, so the clean-up needs its own task.
            await Task { try? await self.perform(.remove) { $0.append(temporary) } }.value
            throw error
        }
    }

    /// Finds the real file for a path that can be a link.
    private func target(for path: [UInt8]) async throws -> Target {
        var target = Target(path: path, existing: try await attributesIfExists(path))
        if target.existing?.kind() == .link {
            // The target of the link does not have to exist. Then the write makes it, as a shell does.
            target.path = try await realPath(path)
            target.existing = try await attributesIfExists(target.path)
        }
        guard target.existing?.canBeRegularFile ?? true else {
            throw SFTPError.failure("There is already an item with this name, and it is not a file.")
        }
        return target
    }

    /// `.name.tern-XXXXXXXX`
    private static func temporaryPath(nextTo path: [UInt8]) -> [UInt8] {
        let characters = Array("abcdefghijklmnopqrstuvwxyz0123456789".utf8)
        let suffix = Array(".tern-".utf8) + (0..<8).map { _ in characters[Int.random(in: 0..<characters.count)] }
        // Most file systems permit 255 bytes. Do not cut in the middle of a UTF-8 character.
        var name = RemotePath.lastComponent(path)
        if name.count > 240 {
            var end = 240
            while end > 0, name[end] & 0xc0 == 0x80 { end -= 1 }
            name = Array(name[..<end])
        }
        return RemotePath.join(RemotePath.parent(path), [UInt8(ascii: ".")] + name + suffix)
    }

    /// If `root` edits the file of a user, the new file must not belong to `root`: the user could not read it.
    private func copyOwner(of existing: Attributes, to handle: [UInt8]) async throws {
        guard let owner = existing.owner else { return }
        let new = try await connection.request(.fstat, { $0.append(handle) }) { reply -> Attributes? in
            if case .attributes(let attributes) = reply { attributes } else { nil }
        }
        guard new.owner != owner else { return }
        do {
            try await perform(.fsetstat) {
                $0.append(handle)
                $0.append(Attributes(owner: owner))
            }
        } catch let error as SFTPError where error != .cancelled && error != .connectionClosed {
            throw SFTPError.failure(
                "The file belongs to a different user or group. Tern cannot replace it without a change of the owner."
            )
        }
    }

    private func writeAll(
        _ handle: [UInt8], next: () throws -> [UInt8]?, progress: (UInt64) -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Int.self) { group in
            var offset: UInt64 = 0
            var confirmed: UInt64 = 0
            var running = 0
            var isAtEnd = false
            while true {
                while !isAtEnd, running < Self.maximumRequests {
                    guard let block = try next() else {
                        isAtEnd = true
                        break
                    }
                    let start = offset
                    group.addTask {
                        try await self.perform(.write) {
                            $0.append(handle)
                            $0.append(start)
                            $0.append(block)
                        }
                        return block.count
                    }
                    offset += UInt64(block.count)
                    running += 1
                }
                guard let count = try await group.next() else { return }
                running -= 1
                confirmed += UInt64(count)
                progress(confirmed)
            }
        }
    }

    /// Gives the complete temporary file its final name.
    private func commit(_ temporary: [UInt8], to target: Target) async throws {
        guard target.existing != nil else {
            // This request does not replace a file that somebody made in the meantime.
            try await move(temporary, to: target.path)
            return
        }
        if await connection.supports("posix-rename@openssh.com") {
            try await perform(.extended) {
                $0.append("posix-rename@openssh.com")
                $0.append(temporary)
                $0.append(target.path)
            }
            return
        }
        // Without this extension, the server cannot replace a file in one step. Keep the old file under a different
        // name until the new one is there.
        let old = Self.temporaryPath(nextTo: target.path)
        try await move(target.path, to: old)
        do {
            try await move(temporary, to: target.path)
        } catch {
            do {
                try await move(old, to: target.path)
            } catch {
                let name = UntrustedText.singleLine(RemotePath.text(RemotePath.lastComponent(old)), limit: 300)
                throw SFTPError.failure("The old file could not get its name back. It is now “\(name)”.")
            }
            throw error
        }
        try? await perform(.remove) { $0.append(old) }
    }

    private func move(_ from: [UInt8], to: [UInt8]) async throws {
        try await perform(.rename) {
            $0.append(from)
            $0.append(to)
        }
    }
}

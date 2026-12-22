import Foundation
import TernCore
import Testing

@testable import TernSFTP

/// Runs a real `sftp-server` process and talks to it through pipes.
///
/// `@unchecked Sendable`: `process` is used only in `init` and `close`, and `Process.terminate` only sends a signal.
/// The file handles are used only for their descriptors, which do not change, and they stay open until `deinit`.
final class ProcessChannel: ByteStreamChannel, @unchecked Sendable {
    /// Set `TERN_SFTP_SERVER` to use a specific version.
    static let server: String? = [
        ProcessInfo.processInfo.environment["TERN_SFTP_SERVER"], "/usr/libexec/sftp-server",
        "/usr/lib/openssh/sftp-server", "/usr/lib/ssh/sftp-server",
    ].compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(_ command: [String]) throws {
        // Without this, a write to a stopped server ends the test process.
        signal(SIGPIPE, SIG_IGN)
        process.executableURL = URL(filePath: command[0])
        process.arguments = Array(command.dropFirst())
        process.standardInput = input
        process.standardOutput = output
        try process.run()
    }

    func read() async throws -> [UInt8]? {
        await withCheckedContinuation { continuation in
            // Not a dispatch queue: a blocked read would take a thread from the pool that also runs the Swift tasks.
            Thread.detachNewThread { [self] in
                var buffer = [UInt8](repeating: 0, count: 65536)
                let count = Foundation.read(output.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
                continuation.resume(returning: count > 0 ? Array(buffer[..<count]) : nil)
            }
        }
    }

    func write(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            Thread.detachNewThread { [self] in
                var rest = bytes[...]
                while !rest.isEmpty {
                    let count = rest.withUnsafeBytes {
                        Foundation.write(input.fileHandleForWriting.fileDescriptor, $0.baseAddress, $0.count)
                    }
                    guard count > 0 else { return continuation.resume(throwing: SFTPError.connectionClosed) }
                    rest = rest.dropFirst(count)
                }
                continuation.resume()
            }
        }
    }

    func close() async {
        process.terminate()
    }
}

/// A client with a real server and an empty folder.
struct TestServer {
    enum User { case current, unprivileged }

    let client: SFTPClient
    let folder: URL
    var path: String { folder.path(percentEncoded: false) }

    static let isRoot = getuid() == 0

    /// `shell` runs before the server, for example to set limits.
    static func run(
        _ arguments: [String] = [], as user: User = .current, shell: String = ":",
        _ body: (TestServer) async throws -> Void
    ) async throws {
        var server = try #require(ProcessChannel.server)
        let base = FileManager.default.temporaryDirectory.appending(path: "tern-sftp-\(UUID())")
        let folder = base.appending(path: "work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        var prefix = ""
        if user == .unprivileged, isRoot {
            // The user `nobody` possibly cannot enter the folder of the server program.
            let copy = base.appending(path: "server").path(percentEncoded: false)
            try FileManager.default.copyItem(atPath: server, toPath: copy)
            server = copy
            prefix = "setpriv --reuid=65534 --regid=65534 --clear-groups "
        }
        // Start in the empty folder, so that a relative path cannot reach other files. Later options win.
        let command =
            "\(shell); exec \(prefix)\(server) -d '\(folder.path(percentEncoded: false))' "
            + arguments.joined(separator: " ")
        let client = try await SFTPClient(channel: try ProcessChannel(["/bin/sh", "-c", command]))
        do {
            try await body(TestServer(client: client, folder: folder))
            await client.close()
        } catch {
            await client.close()
            throw error
        }
    }

    // MARK: Local access to the same files

    func url(_ name: String) -> URL { folder.appending(path: name) }
    func remote(_ name: String) -> String { RemotePath.join(path, name) }

    func create(_ name: String, _ content: String = "", mode: Int? = nil) throws {
        try Data(content.utf8).write(to: url(name))
        if let mode { try setMode(mode, name) }
    }

    func setMode(_ mode: Int, _ name: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: remote(name))
    }

    func mode(_ name: String) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: remote(name))[.posixPermissions] as? Int)
    }

    func content(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: url(name)), as: UTF8.self)
    }

    /// All names, also hidden ones. The order is fixed.
    func names(_ name: String = "") throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: remote(name)).sorted()
    }

    func exists(_ name: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: remote(name))) != nil
    }
}

/// Random data, so that a block in the wrong position is an error.
func writeRandomFile(_ url: URL, megabytes: Int, extra: Int = 0) throws {
    try Data().write(to: url)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    let random = try FileHandle(forReadingFrom: URL(filePath: "/dev/urandom"))
    defer { try? random.close() }
    for count in Array(repeating: 1 << 20, count: megabytes) + [extra] where count > 0 {
        let data = try #require(try random.read(upToCount: count))
        try #require(data.count == count)
        try handle.write(contentsOf: data)
    }
}

/// Starts work, cancels it when `progress` reports at least `threshold` bytes, and gives the result.
func cancelled(
    after threshold: UInt64,
    _ work: @Sendable @escaping (@Sendable @escaping (UInt64, UInt64?) -> Void) async throws -> Void
) async -> Result<Void, any Error> {
    let (stream, continuation) = AsyncStream.makeStream(of: UInt64.self)
    let task = Task { try await work { count, _ in continuation.yield(count) } }
    for await count in stream where count >= threshold { break }
    task.cancel()
    return await task.result
}

func expect(_ result: Result<Void, any Error>, throws expected: SFTPError) {
    #expect { try result.get() } throws: { $0 as? SFTPError == expected }
}

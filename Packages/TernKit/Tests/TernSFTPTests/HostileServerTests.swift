import Foundation
import Synchronization
import TernCore
import Testing

@testable import TernSFTP

private let file: UInt32 = 0o100644
private let folder: UInt32 = 0o040755

/// Servers that break the rules. No test needs a real server.
@Suite(.timeLimit(.minutes(5)))
struct HostileServerTests {
    // MARK: Start

    @Test(arguments: [
        // Text from a shell start file: the first 4 bytes are a very large length.
        Array("Welcome to the server!\r\n".utf8),
        [0, 0, 0, 0], [0, 0, 0, 4, 2, 0, 0, 0], [0xff, 0xff, 0xff, 0xff, 2],
        [0, 0, 0, 5, 101, 0, 0, 0, 3],  // not a version packet
        [0, 0, 0, 9, 2, 0, 0, 0, 3, 0, 0, 0, 9],  // the length of the extension name is too large
        [0, 0, 0, 10, 2, 0, 0, 0, 3, 0, 0, 0, 1, 65],  // an extension without data
    ])
    func wrongStart(bytes: [UInt8]) async {
        let server = FakeServer.withoutStart { _ in bytes }
        await #expect { try await SFTPClient(channel: server) } throws: {
            if case SFTPError.protocolError = $0 { true } else { false }
        }
        #expect(await server.isClosed)
    }

    @Test func otherStartProblems() async throws {
        let old = FakeServer.withoutStart { _ in packet(.version, 2) }
        await #expect(throws: SFTPError.unsupported) { try await SFTPClient(channel: old) }
        #expect(await old.isClosed)

        let silent = FakeServer.withoutStart { _ in [] }
        let task = Task { _ = try await SFTPClient(channel: silent) }
        try await waitUntil { await silent.requests == [.initialize] }
        task.cancel()
        expect(await task.result, throws: .cancelled)
        #expect(await silent.isClosed)

        let ending = FakeServer.withoutStart { _ in [] }
        let second = Task { _ = try await SFTPClient(channel: ending) }
        try await waitUntil { await ending.requests == [.initialize] }
        await ending.close()
        expect(await second.result, throws: .connectionClosed)
    }

    // MARK: Damaged replies

    @Test(arguments: DamagedReply.all)
    func damagedReply(_ damage: DamagedReply) async throws {
        let server = FakeServer { damage.reply($0.id) }
        let client = try await SFTPClient(channel: server)
        await #expect { try await client.home() } throws: {
            if case SFTPError.protocolError = $0 { true } else { false }
        }
        try await waitUntil { await server.isClosed }
        await #expect(throws: SFTPError.connectionClosed) { try await client.home() }
    }

    @Test func secondReplyToOneRequest() async throws {
        let server = FakeServer { names($0.id, [("/a", folder)]) + names($0.id, [("/b", folder)]) }
        let client = try await SFTPClient(channel: server)
        #expect(try await client.home() == "/a")
        try await waitUntil { await server.isClosed }
    }

    @Test func allRequestsFailWhenTheConnectionEnds() async throws {
        let server = FakeServer { _ in [] }
        let client = try await SFTPClient(channel: server)
        let tasks = (0..<20).map { _ in Task { _ = try await client.home() } }
        try await waitUntil { await server.requests.count == 21 }
        // The end comes in the middle of a packet.
        await server.send([0, 0, 1])
        await server.close()
        for task in tasks { expect(await task.result, throws: .connectionClosed) }
        await #expect(throws: SFTPError.connectionClosed) { try await client.home() }
    }

    @Test func repliesInSmallPieces() async throws {
        let ids = Mutex<[UInt32]>([])
        let server = FakeServer { request in
            ids.withLock { $0.append(request.id) }
            return []
        }
        let client = try await SFTPClient(channel: server)
        let tasks = (0..<3).map { _ in Task { try await client.home() } }
        try await waitUntil { ids.withLock { $0.count } == 3 }
        // Also in the reverse order.
        for id in ids.withLock({ $0 }).reversed() {
            for byte in names(id, [("/\(id)", folder)]) { await server.send([byte]) }
        }
        var results: Set<String> = []
        for task in tasks { results.insert(try await task.value) }
        #expect(results == Set(ids.withLock { $0 }.map { "/\($0)" }))
    }

    /// Changes random bytes in good replies. Each call must end, with a result or with an error.
    @Test func randomDamage() async throws {
        for seed in 0..<400 {
            let random = Mutex(Randomizer(seed: UInt64(seed)))
            let server = FakeServer { request in
                var reply: [UInt8] =
                    switch request.type {
                    case .opendir, .open: packet(.handle, request.id) { $0.append("h") }
                    case .readdir: names(request.id, [("a", file), ("b", folder)])
                    case .lstat, .stat: packet(.attributes, request.id) { $0.append(Attributes(permissions: folder)) }
                    case .realpath: names(request.id, [("/", folder)])
                    default: status(request.id, 0)
                    }
                random.withLock { random in
                    if random.next() % 3 == 0 {
                        reply[Int(random.next() % UInt64(reply.count))] = UInt8(truncatingIfNeeded: random.next())
                    }
                    if random.next() % 9 == 0 { reply.removeLast(Int(random.next() % UInt64(reply.count))) }
                }
                return reply
            }
            let client = try await SFTPClient(channel: server)
            let task = Task { try await client.list("/") }
            // A damaged length can make the client wait for more data. Then the end of the connection must stop it.
            let end = Task {
                try await Task.sleep(for: .milliseconds(20))
                await server.close()
            }
            _ = await task.result
            end.cancel()
            await client.close()
        }
    }

    // MARK: Listings

    @Test func ignoresNamesThatLeaveTheFolder() async throws {
        let done = Mutex(false)
        let server = FakeServer { request in
            switch request.type {
            case .opendir: return packet(.handle, request.id) { $0.append("h") }
            case .readdir:
                let isDone = done.withLock { value in
                    defer { value = true }
                    return value
                }
                return isDone
                    ? status(request.id, 1)
                    : names(
                        request.id,
                        [
                            (".", folder), ("..", folder), ("", file), ("../../etc/passwd", file), ("/etc", folder),
                            ("a/b", file), ("a\0b", file), ("/\u{301}", file), ("good", file), ("..x", file),
                        ])
            default: return status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        #expect(try await client.list("/dir").map(\.path) == ["/dir/good", "/dir/..x"])
    }

    @Test func listingWithoutAnEnd() async throws {
        let server = FakeServer { request in
            switch request.type {
            case .opendir: packet(.handle, request.id) { $0.append("h") }
            case .readdir: names(request.id, Array(repeating: (String(repeating: "a", count: 200), file), count: 1000))
            default: status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.tooLarge) { try await client.list("/dir") }
        try await waitUntil { await server.requests.last == .close }
    }

    @Test func deleteOfFoldersWithoutAnEnd() async throws {
        let isListed = Mutex(false)
        let server = FakeServer { request in
            var body = request.body
            switch request.type {
            case .lstat: return packet(.attributes, request.id) { $0.append(Attributes(permissions: folder)) }
            case .opendir: return packet(.handle, request.id) { $0.append("h") }
            case .realpath:
                let path = RemotePath.text(try body.string())
                return names(request.id, [(path, folder)])
            case .readdir:
                // Each folder has one folder in it.
                let isDone = isListed.withLock { value in
                    defer { value.toggle() }
                    return value
                }
                return isDone
                    ? status(request.id, 1) : names(request.id, [(String(repeating: "a", count: 200), folder)])
            default: return status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.failure("The folders are too deep.")) {
            try await client.delete(RemoteFile(name: "a", path: "/a", kind: .directory))
        }
    }

    /// This server would delete everything. Do not run this test with a real server.
    @Test(arguments: ["/", "//", "/..", "/.", "/d/.", "/d/..", "/d/../", ".", "..", "", "a\0b"])
    func refusesDangerousDeletes(path: String) async throws {
        let server = FakeServer { request in
            switch request.type {
            case .lstat, .stat: packet(.attributes, request.id) { $0.append(Attributes(permissions: folder)) }
            case .realpath: names(request.id, [("/", folder)])
            default: status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.self) {
            try await client.delete(RemoteFile(name: "x", path: path, kind: .directory))
        }
        let requests = await server.requests
        #expect(requests.allSatisfy { [.initialize, .realpath, .lstat].contains($0) })
    }

    /// The server (or a user on it) puts a link in the place of a folder while the delete is active.
    @Test func deleteStopsAtAReplacedFolder() async throws {
        let server = FakeServer { request in
            var body = request.body
            switch request.type {
            case .lstat: return packet(.attributes, request.id) { $0.append(Attributes(permissions: folder)) }
            case .opendir: return packet(.handle, request.id) { $0.append("h") }
            case .realpath:
                let path = RemotePath.text(try body.string())
                return names(request.id, [(path == "/a" ? "/etc" : path, folder)])
            case .readdir: return names(request.id, [("passwd", file)])
            default: return status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.self) {
            try await client.delete(RemoteFile(name: "a", path: "/a", kind: .directory))
        }
        let requests = await server.requests
        #expect(!requests.contains(.remove) && !requests.contains(.rmdir) && !requests.contains(.readdir))
    }

    // MARK: Data

    /// Sends short blocks, in a random order.
    @Test func shortReads() async throws {
        let content = (0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }
        let server = FakeServer { request in try Self.fileReply(request, content: content, size: 300_000, maximum: 1000)
        }
        let client = try await SFTPClient(channel: server)
        #expect(try await client.read("/f", limit: 1 << 20) == Data(content))
    }

    /// The size from the server is wrong in both directions.
    @Test(arguments: [0, 1, 40_000, 99_999, 100_001, 10_000_000, UInt64.max])
    func wrongSize(size: UInt64) async throws {
        let content = (0..<100_000).map { UInt8(truncatingIfNeeded: $0 >> 5) }
        let server = FakeServer { request in try Self.fileReply(request, content: content, size: size, maximum: 40_000)
        }
        let client = try await SFTPClient(channel: server)
        let target = FileManager.default.temporaryDirectory.appending(path: "tern-\(UUID())")
        defer { try? FileManager.default.removeItem(at: target) }
        try await client.download("/f", to: target) { count, total in if let total { #expect(count <= total) } }
        #expect(try Data(contentsOf: target) == Data(content))
    }

    @Test(arguments: [0, 32769, 200_000])
    func wrongBlockLength(length: Int) async throws {
        let server = FakeServer { request in
            request.type == .read
                ? packet(.data, request.id) { $0.append([UInt8](repeating: 1, count: length)) }
                : try Self.fileReply(request, content: [], size: 100, maximum: 0)
        }
        let client = try await SFTPClient(channel: server)
        await #expect { try await client.read("/f", limit: 1000) } throws: {
            if case SFTPError.protocolError = $0 { true } else { false }
        }
    }

    @Test func fileWithoutAnEnd() async throws {
        let server = FakeServer { request in
            request.type == .read
                ? packet(.data, request.id) { $0.append([UInt8](repeating: 1, count: 32768)) }
                : try Self.fileReply(request, content: [], size: 0, maximum: 0)
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.tooLarge) { try await client.read("/f", limit: 1_000_000) }
    }

    private static func fileReply(
        _ request: FakeServer.Request, content: [UInt8], size: UInt64, maximum: Int
    ) throws -> [UInt8] {
        var body = request.body
        switch request.type {
        case .stat:
            return packet(.attributes, request.id) {
                $0.append(Attributes.sizeFlag | Attributes.permissionsFlag)
                $0.append(size)
                $0.append(file)
            }
        case .open: return packet(.handle, request.id) { $0.append("h") }
        case .read:
            _ = try body.string()
            let start = try body.uint64()
            let count = min(Int(try body.uint32()), maximum)
            guard start < UInt64(content.count) else { return status(request.id, 1) }
            return packet(.data, request.id) { $0.append(Array(content.dropFirst(Int(start)).prefix(count))) }
        default: return status(request.id, 0)
        }
    }

    // MARK: Errors and cancellation

    @Test func statusCodes() async throws {
        let code = Mutex<UInt32>(0)
        let server = FakeServer { request in status(request.id, code.withLock { $0 }, "bad\u{1b}[31m\u{202E} text\n") }
        let client = try await SFTPClient(channel: server)
        for (value, error) in [
            (2, .notFound), (3, .permissionDenied), (8, .unsupported), (4, .failure("bad[31m text")),
            (77, .failure("bad[31m text")),
        ] as [(UInt32, SFTPError)] {
            code.withLock { $0 = value }
            await #expect(throws: error) { try await client.home() }
        }
    }

    @Test func statusWithoutText() async throws {
        let server = FakeServer { request in packet(.status, request.id) { $0.append(UInt32(4)) } }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.failure("The server reported error 4.")) { try await client.home() }
    }

    @Test func cancelsOneRequestAndIgnoresItsReply() async throws {
        let ids = Mutex<[UInt32]>([])
        let server = FakeServer { request in
            ids.withLock { $0.append(request.id) }
            return []
        }
        let client = try await SFTPClient(channel: server)
        let first = Task { _ = try await client.home() }
        try await waitUntil { ids.withLock { $0.count } == 1 }
        let second = Task { try await client.home() }
        try await waitUntil { ids.withLock { $0.count } == 2 }
        first.cancel()
        expect(await first.result, throws: .cancelled)
        for id in ids.withLock({ $0 }) { await server.send(names(id, [("/\(id)", folder)])) }
        #expect(try await second.value == "/\(ids.withLock { $0[1] })")
        #expect(await !server.isClosed)

        let third = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try await client.home()
        }
        expect(await third.result, throws: .cancelled)
        #expect(ids.withLock { $0.count } == 2)
    }

    /// The server opens the file after the user cancelled. The client must close it.
    @Test func closesAFileThatOpensTooLate() async throws {
        let openID = Mutex<UInt32?>(nil)
        let server = FakeServer { request in
            if request.type == .open {
                openID.withLock { $0 = request.id }
                return []
            }
            return try Self.fileReply(request, content: [], size: 1, maximum: 0)
        }
        let client = try await SFTPClient(channel: server)
        let task = Task { _ = try await client.read("/f", limit: 10) }
        try await waitUntil { openID.withLock { $0 } != nil }
        task.cancel()
        expect(await task.result, throws: .cancelled)
        #expect(await !server.requests.contains(.close))
        await server.send(packet(.handle, try #require(openID.withLock { $0 })) { $0.append("h") })
        try await waitUntil { await server.requests.last == .close }
    }

    /// Requests that did not leave the phone yet must not have an effect after the user cancelled them.
    @Test func neverSendsCancelledRequests() async throws {
        let server = FakeServer { request in status(request.id, 0) }
        let client = try await SFTPClient(channel: server)
        await server.setAcceptsData(false)
        let first = Task { try await client.setPermissions(0, at: "/first") }
        try await Task.sleep(for: .milliseconds(20))
        let second = Task { try await client.setPermissions(0, at: "/second") }
        try await Task.sleep(for: .milliseconds(20))
        second.cancel()
        expect(await second.result, throws: .cancelled)
        await server.setAcceptsData(true)
        try await first.value
        await client.close()
        #expect(await server.requests == [.initialize, .setstat])
    }

    @Test func closesTheChannelWithoutAnOwner() async throws {
        let server = FakeServer { _ in [] }
        do {
            _ = try await SFTPClient(channel: server)
        }
        try await waitUntil { await server.isClosed }
    }

    // MARK: Replacement without the rename extension

    /// The second rename fails. The old file must get its name back, or the user must know the new name.
    @Test(arguments: [true, false])
    func restoresTheOldFile(canRestore: Bool) async throws {
        let moves = Mutex<[(String, String)]>([])
        let server = FakeServer { request in
            var body = request.body
            switch request.type {
            case .lstat, .fstat:
                return packet(.attributes, request.id) { $0.append(Attributes(permissions: file)) }
            case .open: return packet(.handle, request.id) { $0.append("h") }
            case .rename:
                let move = (RemotePath.text(try body.string()), RemotePath.text(try body.string()))
                let count = moves.withLock { moves in
                    moves.append(move)
                    return moves.count
                }
                return status(request.id, count == 2 || count == 3 && !canRestore ? 4 : 0, "no")
            default: return status(request.id, 0)
            }
        }
        let client = try await SFTPClient(channel: server)
        let result = await Task { try await client.write(Data("new".utf8), to: "/d/f") }.result
        let list = moves.withLock { $0 }
        #expect(list.count == 3)
        let old = list[0].1
        #expect(old.hasPrefix("/d/.f.tern-"))
        #expect(list[0].0 == "/d/f" && list[1].1 == "/d/f")
        #expect(list[2] == (old, "/d/f"))
        if canRestore {
            expect(result, throws: .failure("no"))
        } else {
            #expect { try result.get() } throws: {
                if case SFTPError.failure(let text) = $0 { text.contains(RemotePath.lastComponent(old)) } else { false }
            }
        }
        // Only the temporary file is removed.
        #expect(await server.requests.filter { $0 == .remove }.count == 1)
    }

    @Test func refusesToRenameOverAFileOnEachServer() async throws {
        // This server would replace the file.
        let server = FakeServer { request in
            request.type == .lstat
                ? packet(.attributes, request.id) { $0.append(Attributes(permissions: file)) } : status(request.id, 0)
        }
        let client = try await SFTPClient(channel: server)
        await #expect(throws: SFTPError.self) { try await client.rename("/a", to: "/b") }
        #expect(await !server.requests.contains(.rename))
    }
}

struct DamagedReply: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let reply: @Sendable (UInt32) -> [UInt8]

    init(_ name: String, _ reply: @escaping @Sendable (UInt32) -> [UInt8]) {
        testDescription = name
        self.reply = reply
    }

    /// Each one is a wrong reply to `realpath`.
    static let all: [DamagedReply] = [
        .init("too long") { _ in [0, 4, 4, 1, 104] },
        .init("extremely long") { _ in [0x7f, 0xff, 0xff, 0xff] },
        .init("too short") { _ in [0, 0, 0, 1, 104] },
        .init("wrong number") { names($0 + 1, [("/", folder)]) },
        .init("unknown type") { [0, 0, 0, 5, 77] + bigEndian($0) },
        .init("wrong type") { packet(.attributes, $0) { $0.append(Attributes()) } },
        .init("request as reply") { packet(.remove, $0) { $0.append("/etc") } },
        .init("no fields") { packet(.name, $0) },
        .init("huge count") { packet(.name, $0) { $0.append(UInt32.max) } },
        .init("wrong count") {
            packet(.name, $0) {
                $0.append(UInt32(3))
                $0.append(String(repeating: "\0", count: 32))
            }
        },
        .init("name longer than packet") {
            packet(.name, $0) {
                $0.append(UInt32(1))
                $0.append(UInt32.max)
                $0.append(UInt64(0))
            }
        },
        .init("two names") { names($0, [("/a", folder), ("/b", folder)]) },
        .init("no names") { names($0, []) },
        .init("unknown attributes") {
            packet(.name, $0) {
                $0.append(UInt32(1))
                $0.append("/")
                $0.append("")
                $0.append(UInt32(0x100))
            }
        },
        .init("endless attributes") {
            packet(.name, $0) {
                $0.append(UInt32(1))
                $0.append("/")
                $0.append("")
                $0.append(Attributes.extendedFlag)
                $0.append(UInt32.max)
            }
        },
        .init("long handle") { packet(.handle, $0) { $0.append(String(repeating: "a", count: 257)) } },
        .init("success without data") { status($0, 0) },
    ]
}

private func bigEndian(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }

/// The same numbers in each run, so that a failure can be repeated.
private struct Randomizer: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}

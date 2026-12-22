import Foundation
import TernCore
import Testing

@testable import TernSFTP

/// Tests with the real OpenSSH server.
@Suite(.enabled(if: ProcessChannel.server != nil), .timeLimit(.minutes(5)))
struct SFTPServerTests {
    // MARK: Information

    @Test func listsManyFiles() async throws {
        try await TestServer.run { server in
            for index in 0..<5000 { try server.create("file \(index)") }
            let files = try await server.client.list(server.path)
            #expect(files.count == 5000)
            #expect(Set(files.map(\.name)) == Set((0..<5000).map { "file \($0)" }))
            #expect(files.allSatisfy { $0.path == server.remote($0.name) && $0.kind == .file && $0.id == $0.path })
        }
    }

    @Test func givesFileInformation() async throws {
        try await TestServer.run { server in
            try server.create("a", "12345", mode: 0o4640)
            try FileManager.default.createDirectory(at: server.url("d"), withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(atPath: server.remote("l"), withDestinationPath: "a")
            try FileManager.default.createSymbolicLink(atPath: server.remote("broken"), withDestinationPath: "no")
            #expect(mkfifo(server.remote("pipe"), 0o600) == 0)

            let files = Dictionary(
                uniqueKeysWithValues: try await server.client.list(server.path).map { ($0.name, $0) })
            #expect(
                files.mapValues(\.kind) == ["a": .file, "d": .directory, "l": .link, "broken": .link, "pipe": .other])
            let file = try #require(files["a"])
            #expect(file.size == 5)
            #expect(file.permissions == 0o4640)
            #expect(file.ownerID == getuid())
            let modifiedAt = try #require(file.modifiedAt)
            #expect(abs(modifiedAt.timeIntervalSinceNow) < 3600)

            let client = server.client
            #expect(try await client.info(server.remote("a"), followsLinks: true) == file)
            #expect(try await client.info(server.remote("l"), followsLinks: true).kind == .file)
            #expect(try await client.info(server.remote("l"), followsLinks: false).kind == .link)
            #expect(try await client.linkTarget(server.remote("l")) == "a")
            #expect(try await client.linkTarget(server.remote("broken")) == "no")
            await #expect(throws: SFTPError.notFound) {
                try await client.info(server.remote("broken"), followsLinks: true)
            }
            await #expect(throws: SFTPError.notFound) {
                try await client.info(server.remote("no"), followsLinks: false)
            }
        }
    }

    @Test func listErrors() async throws {
        try await TestServer.run { server in
            try server.create("file")
            await #expect(throws: SFTPError.notADirectory) { try await server.client.list(server.remote("file")) }
            await #expect(throws: SFTPError.notFound) { try await server.client.list(server.remote("no")) }
        }
    }

    @Test func usesTheStartFolderForRelativePaths() async throws {
        try await TestServer.run(["-d", "/usr"]) { server in
            #expect(try await server.client.home() == "/usr")
            let files = try await server.client.list("bin/..")
            #expect(files.contains { $0.path == "/usr/bin/../bin" })
            #expect(try await server.client.info("bin", followsLinks: true).path == "/usr/bin")
        }
    }

    // MARK: Transfers

    @Test func copiesALargeFileInBothDirections() async throws {
        try await TestServer.run { server in
            let source = server.url("source")
            let size = UInt64(64 << 20) + 12345
            try writeRandomFile(source, megabytes: 64, extra: 12345)
            for (name, copy) in [("up", true), ("down", false)] {
                let (stream, continuation) = AsyncStream.makeStream(of: (UInt64, UInt64?).self)
                if copy {
                    try await server.client.upload(source, to: server.remote(name)) { continuation.yield(($0, $1)) }
                } else {
                    try await server.client.download(server.remote("source"), to: server.url(name)) {
                        continuation.yield(($0, $1))
                    }
                }
                continuation.finish()
                #expect(
                    FileManager.default.contentsEqual(atPath: server.remote("source"), andPath: server.remote(name)))
                var last: UInt64 = 0
                for await (count, total) in stream {
                    #expect(count >= last && total == size)
                    last = count
                }
                #expect(last == size)
            }
            #expect(try server.mode("down") == 0o600)
            #expect(try server.names() == ["down", "source", "up"])
        }
    }

    /// The limits of the block size are the usual places for errors.
    @Test func copiesFilesOfEachSize() async throws {
        try await TestServer.run { server in
            for size in [0, 1, 32767, 32768, 32769, 65536, 32 * 32768, 32 * 32768 + 1] {
                try writeRandomFile(server.url("a"), megabytes: 0, extra: size)
                let data = try Data(contentsOf: server.url("a"))
                try await server.client.upload(server.url("a"), to: server.remote("b")) { _, _ in }
                #expect(try Data(contentsOf: server.url("b")) == data)
                try await server.client.download(server.remote("b"), to: server.url("c")) { _, _ in }
                #expect(try Data(contentsOf: server.url("c")) == data)
                #expect(try await server.client.read(server.remote("b"), limit: size) == data)
                try await server.client.write(data, to: server.remote("d"))
                #expect(try Data(contentsOf: server.url("d")) == data)
                if size > 0 {
                    await #expect(throws: SFTPError.tooLarge) {
                        try await server.client.read(server.remote("b"), limit: size - 1)
                    }
                }
            }
        }
    }

    #if os(Linux)
    @Test func readsFilesWithoutASize() async throws {
        try await TestServer.run { server in
            let expected = try Data(contentsOf: URL(filePath: "/proc/version"))
            #expect(try await server.client.info("/proc/version", followsLinks: true).size == 0)
            #expect(try await server.client.read("/proc/version", limit: 10000) == expected)
            await #expect(throws: SFTPError.tooLarge) { try await server.client.read("/proc/version", limit: 10) }
            // This file needs more than one read.
            try await server.client.download("/proc/kallsyms", to: server.url("symbols")) { _, total in
                #expect(total == nil)
            }
            #expect(try Data(contentsOf: server.url("symbols")).count > 100_000)
        }
    }

    @Test func refusesDevicesAndPipes() async throws {
        try await TestServer.run { server in
            #expect(mkfifo(server.remote("pipe"), 0o600) == 0)
            for path in ["/dev/zero", server.remote("pipe"), server.path] {
                await #expect(throws: SFTPError.failure("This item is not a file.")) {
                    try await server.client.read(path, limit: 10)
                }
            }
            await #expect(throws: SFTPError.self) {
                try await server.client.write(Data(), to: server.remote("pipe"))
            }
            // The compiler does not see a `try` that is only in a macro.
            let names = try server.names()
            #expect(names == ["pipe"])
        }
    }
    #endif

    @Test func readsAFileThatGrows() async throws {
        try await TestServer.run { server in
            try writeRandomFile(server.url("log"), megabytes: 4)
            let handle = try FileHandle(forWritingTo: server.url("log"))
            try handle.seekToEnd()
            let writer = Task {
                // With a limit, because a slow reader never reaches the end of an endless file.
                for _ in 0..<500 where !Task.isCancelled {
                    try handle.write(contentsOf: Data(repeating: 65, count: 5000))
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            try await server.client.download(server.remote("log"), to: server.url("copy")) { count, total in
                if let total { #expect(count <= total) }
            }
            writer.cancel()
            _ = await writer.result
            let (log, copy) = (try Data(contentsOf: server.url("log")), try Data(contentsOf: server.url("copy")))
            #expect(copy.count >= 4 << 20)
            #expect(log.starts(with: copy))
        }
    }

    @Test func runsRequestsAtTheSameTime() async throws {
        try await TestServer.run { server in
            let client = server.client
            try writeRandomFile(server.url("big"), megabytes: 8)
            for index in 0..<50 { try server.create("f\(index)", "content \(index)") }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for index in 0..<4 {
                    group.addTask {
                        try await client.download(server.remote("big"), to: server.url("down\(index)")) { _, _ in }
                        try await client.upload(server.url("big"), to: server.remote("up\(index)")) { _, _ in }
                    }
                }
                for index in 0..<200 {
                    group.addTask {
                        let data = try await client.read(server.remote("f\(index % 50)"), limit: 100)
                        #expect(String(decoding: data, as: UTF8.self) == "content \(index % 50)")
                        _ = try await client.list(server.path)
                    }
                }
                try await group.waitForAll()
            }
            for index in 0..<4 {
                for name in ["down\(index)", "up\(index)"] {
                    #expect(
                        FileManager.default.contentsEqual(atPath: server.remote("big"), andPath: server.remote(name)))
                }
            }
        }
    }

    // MARK: Cancellation and failure

    @Test func cancelsTransfers() async throws {
        try await TestServer.run { server in
            let client = server.client
            try writeRandomFile(server.url("big"), megabytes: 64)
            try server.create("old", "old")
            let before = try server.names()

            expect(
                await cancelled(after: 1 << 20) { progress in
                    try await client.upload(server.url("big"), to: server.remote("old"), progress: progress)
                }, throws: .cancelled)
            #expect(try server.names() == before)
            #expect(try server.content("old") == "old")

            expect(
                await cancelled(after: 1 << 20) { progress in
                    try await client.download(server.remote("big"), to: server.url("old"), progress: progress)
                }, throws: .cancelled)
            #expect(try server.names() == before)
            #expect(try server.content("old") == "old")

            // The connection still works, and the server has no open files.
            #expect(try await client.read(server.remote("old"), limit: 10) == Data("old".utf8))
        }
    }

    @Test func cancelsAtRandomTimes() async throws {
        try await TestServer.run { server in
            let client = server.client
            try writeRandomFile(server.url("big"), megabytes: 1)
            try server.create("target", "old")
            let new = try Data(contentsOf: server.url("big"))
            for step in 0..<60 {
                let task = Task { try await client.upload(server.url("big"), to: server.remote("target")) { _, _ in } }
                try await Task.sleep(for: .microseconds(step * 500))
                task.cancel()
                let result = await task.result
                // Either all or nothing. A success is possible if the file was already complete.
                let content = try Data(contentsOf: server.url("target"))
                switch result {
                case .success: #expect(content == new)
                case .failure(let error):
                    #expect(error as? SFTPError == .cancelled)
                    #expect(content == Data("old".utf8))
                }
                #expect(try server.names() == ["big", "target"])
                try server.create("target", "old")
            }
            // More than the number of files that a server can have open, if each round would lose one.
            _ = try await client.list(server.path)
        }
    }

    @Test func stopsWhenTheConnectionCloses() async throws {
        try await TestServer.run { server in
            let client = server.client
            try writeRandomFile(server.url("big"), megabytes: 64)
            let (stream, continuation) = AsyncStream.makeStream(of: UInt64.self)
            let task = Task {
                try await client.download(server.remote("big"), to: server.url("copy")) { count, _ in
                    continuation.yield(count)
                }
            }
            for await count in stream where count > 1 << 20 { break }
            await client.close()
            expect(await task.result, throws: .connectionClosed)
            #expect(try server.names() == ["big"])
            await #expect(throws: SFTPError.connectionClosed) { try await client.home() }
            await client.close()
        }
    }

    /// The disk becomes full (here: a limit for the file size) in the middle of the upload.
    @Test func removesTheTemporaryFileAfterAnError() async throws {
        try await TestServer.run(shell: "trap '' XFSZ; ulimit -f 1000") { server in
            try writeRandomFile(server.url("big"), megabytes: 4)
            try server.create("target", "old")
            await #expect(throws: SFTPError.failure("Failure")) {
                try await server.client.upload(server.url("big"), to: server.remote("target")) { _, _ in }
            }
            #expect(try server.content("target") == "old")
            #expect(try server.names() == ["big", "target"])
        }
    }

    @Test func permissionErrors() async throws {
        try await TestServer.run(as: .unprivileged) { server in
            let client = server.client
            try server.create("secret", "x", mode: 0)
            try FileManager.default.createDirectory(at: server.url("closed"), withIntermediateDirectories: false)
            try server.setMode(0, "closed")
            try server.setMode(0o555, "")
            await #expect(throws: SFTPError.permissionDenied) {
                try await client.read(server.remote("secret"), limit: 9)
            }
            await #expect(throws: SFTPError.permissionDenied) { try await client.list(server.remote("closed")) }
            await #expect(throws: SFTPError.permissionDenied) {
                try await client.write(Data(), to: server.remote("new"))
            }
            await #expect(throws: SFTPError.permissionDenied) { try await client.createDirectory(server.remote("new")) }
            let file = try await client.info(server.remote("secret"), followsLinks: false)
            await #expect(throws: SFTPError.permissionDenied) { try await client.delete(file) }
            await #expect(throws: SFTPError.permissionDenied) {
                try await client.rename(server.remote("secret"), to: server.remote("new"))
            }
            try server.setMode(0o755, "")
            try server.setMode(0o755, "closed")
            #expect(try server.names() == ["closed", "secret"])
        }
    }

    @Test func readOnlyServer() async throws {
        try await TestServer.run(["-R"]) { server in
            try server.create("a", "old")
            await #expect(throws: SFTPError.permissionDenied) {
                try await server.client.write(Data("new".utf8), to: server.remote("a"))
            }
            await #expect(throws: SFTPError.permissionDenied) {
                try await server.client.setPermissions(0o777, at: server.remote("a"))
            }
            #expect(try server.content("a") == "old")
        }
    }

    @Test func localErrors() async throws {
        try await TestServer.run { server in
            try server.create("a", "x")
            for target in ["no/file", "."] {
                await #expect {
                    try await server.client.download(server.remote("a"), to: server.url(target)) { _, _ in }
                } throws: { if case SFTPError.localFile = $0 { true } else { false } }
            }
            for source in ["no", "."] {
                await #expect {
                    try await server.client.upload(server.url(source), to: server.remote("b")) { _, _ in }
                } throws: { if case SFTPError.localFile = $0 { true } else { false } }
            }
            #expect(try server.names() == ["a"])
        }
    }

    // MARK: Replacement of files

    /// With the rename extension of OpenSSH and without it.
    @Test(arguments: [[], ["-P", "posix-rename"], ["-P", "posix-rename,fsync"]])
    func replacesFilesAndKeepsTheMode(arguments: [String]) async throws {
        try await TestServer.run(arguments) { server in
            for mode in [0o600, 0o644, 0o755, 0o400, 0o4711] {
                try server.create("a", "old", mode: mode)
                try await server.client.write(Data("new".utf8), to: server.remote("a"))
                #expect(try server.content("a") == "new")
                #expect(try server.mode("a") == mode)
                #expect(try server.names() == ["a"])
                try FileManager.default.removeItem(at: server.url("a"))
            }
        }
    }

    @Test func newFilesGetTheModeOfTheServer() async throws {
        try await TestServer.run(["-u", "027"]) { server in
            try await server.client.write(Data(), to: server.remote("a"))
            #expect(try server.mode("a") == 0o640)
        }
    }

    @Test(arguments: [[], ["-P", "posix-rename"]])
    func keepsLinks(arguments: [String]) async throws {
        try await TestServer.run(arguments) { server in
            try FileManager.default.createDirectory(at: server.url("d"), withIntermediateDirectories: false)
            try server.create("d/real", "old", mode: 0o640)
            for (link, target) in [("two", "one"), ("one", "d/real"), ("broken", "d/new"), ("folder", "d")] {
                try FileManager.default.createSymbolicLink(atPath: server.remote(link), withDestinationPath: target)
            }
            try await server.client.write(Data("new".utf8), to: server.remote("two"))
            #expect(try server.content("d/real") == "new")
            #expect(try server.mode("d/real") == 0o640)
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: server.remote("two")) == "one")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: server.remote("one")) == "d/real")

            try await server.client.write(Data("made".utf8), to: server.remote("broken"))
            #expect(try server.content("d/new") == "made")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: server.remote("broken")) == "d/new")

            for name in ["folder", "d"] {
                await #expect(throws: SFTPError.self) { try await server.client.write(Data(), to: server.remote(name)) }
            }
            #expect(try server.names("d") == ["new", "real"])
        }
    }

    @Test(.enabled(if: TestServer.isRoot)) func keepsTheOwner() async throws {
        try await TestServer.run { server in
            try server.create("a", "old", mode: 0o4600)
            #expect(chown(server.remote("a"), 65534, 1) == 0)
            #expect(chmod(server.remote("a"), 0o4600) == 0)
            try await server.client.write(Data("new".utf8), to: server.remote("a"))
            let file = try await server.client.info(server.remote("a"), followsLinks: false)
            #expect((file.ownerID, file.groupID, file.permissions) == (65534, 1, 0o4600))
        }
        // The user `nobody` can write in the folder, but the file belongs to `root`.
        try await TestServer.run(as: .unprivileged) { server in
            try server.create("a", "old", mode: 0o666)
            try server.setMode(0o777, "")
            await #expect { try await server.client.write(Data("new".utf8), to: server.remote("a")) } throws: {
                if case SFTPError.failure(let text) = $0 { text.contains("owner") } else { false }
            }
            #expect(try server.content("a") == "old")
            #expect(try server.names() == ["a"])
        }
    }

    // MARK: Changes

    @Test func createsAndRenames() async throws {
        try await TestServer.run { server in
            let client = server.client
            try await client.createDirectory(server.remote("d"))
            #expect(try await client.info(server.remote("d"), followsLinks: false).kind == .directory)
            let exists = SFTPError.failure("There is already an item with this name.")
            await #expect(throws: exists) { try await client.createDirectory(server.remote("d")) }

            try server.create("a", "a")
            try server.create("b", "b")
            try FileManager.default.createSymbolicLink(atPath: server.remote("broken"), withDestinationPath: "no")
            for name in ["b", "d", "broken"] {
                await #expect(throws: exists) { try await client.rename(server.remote("a"), to: server.remote(name)) }
            }
            try await client.rename(server.remote("a"), to: server.remote("d/c"))
            try await client.rename(server.remote("d"), to: server.remote("e"))
            #expect(try server.names() == ["b", "broken", "e"])
            #expect(try server.content("e/c") == "a")
            await #expect(throws: SFTPError.notFound) {
                try await client.rename(server.remote("x"), to: server.remote("y"))
            }

            try await client.setPermissions(0o1750, at: server.remote("e"))
            #expect(try server.mode("e") == 0o1750)
        }
    }

    @Test func deletesFoldersAndKeepsLinkTargets() async throws {
        try await TestServer.run { server in
            let client = server.client
            let manager = FileManager.default
            try manager.createDirectory(at: server.url("outside"), withIntermediateDirectories: false)
            try server.create("outside/keep", "keep")
            for index in 0..<10 {
                let folder = "tree/a\(index)/b/c"
                try manager.createDirectory(at: server.url(folder), withIntermediateDirectories: true)
                for file in 0..<30 { try server.create("\(folder)/f\(file)") }
                try manager.createSymbolicLink(
                    atPath: server.remote("\(folder)/folder"), withDestinationPath: server.remote("outside"))
                try manager.createSymbolicLink(atPath: server.remote("\(folder)/up"), withDestinationPath: "..")
                try manager.createSymbolicLink(
                    atPath: server.remote("\(folder)/file"), withDestinationPath: server.remote("outside/keep"))
            }
            #if os(Linux)
            // A name that is not UTF-8 must not stop the work.
            #expect(rawCreate(server.path + "/tree/", [0x61, 0xff]))
            #endif
            try manager.createSymbolicLink(atPath: server.remote("link"), withDestinationPath: "outside")
            // The path of the tree goes through a link. That is permitted.
            try manager.createSymbolicLink(atPath: server.remote("here"), withDestinationPath: ".")

            try await client.delete(try await client.info(server.remote("link"), followsLinks: false))
            #expect(try server.names() == ["here", "outside", "tree"])
            try await client.delete(try await client.info(server.remote("here/tree"), followsLinks: false))
            #expect(try server.names() == ["here", "outside"])
            #expect(try server.content("outside/keep") == "keep")
        }
    }

    /// The tests with paths such as `/` are in `HostileServerTests`, where no real file can be lost.
    @Test func refusesToDeleteAChangedItem() async throws {
        try await TestServer.run { server in
            let client = server.client
            try FileManager.default.createDirectory(at: server.url("d"), withIntermediateDirectories: false)
            try server.create("d/a")
            // The list showed a file, but now there is a folder.
            await #expect(throws: SFTPError.self) {
                try await client.delete(RemoteFile(name: "d", path: server.remote("d"), kind: .file))
            }
            await #expect(throws: SFTPError.self) {
                try await client.delete(RemoteFile(name: "a", path: server.remote("d/a"), kind: .directory))
            }
            #expect(try server.names("d") == ["a"])
        }
    }

    // MARK: Names

    @Test func unusualNames() async throws {
        try await TestServer.run { server in
            let client = server.client
            let names = [
                " space ", "quote'\"`$(x)", "new\nline", "👩‍👩‍👧 emoji", "-rf", "*", "\\", "...", "\u{1b}[31m",
                "\u{202E}txt",
                "\u{0301}accent", "~", "%s", String(repeating: "é", count: 127),
            ]
            for name in names {
                try await client.write(Data(name.utf8), to: server.remote(name))
                #expect(try await client.read(server.remote(name), limit: 1000) == Data(name.utf8))
                try await client.write(Data(name.utf8), to: server.remote(name))
            }
            let files = try await client.list(server.path)
            #expect(Set(files.map { Array($0.name.utf8) }) == Set(names.map { Array($0.utf8) }))
            for file in files {
                #expect(try await client.read(file.path, limit: 1000) == Data(file.name.utf8))
                try await client.rename(file.path, to: server.remote("x"))
                try await client.rename(server.remote("x"), to: file.path)
                try await client.delete(file)
            }
            #expect(try server.names().isEmpty)
        }
    }

    #if os(Linux)
    // macOS file systems refuse such names.
    @Test func namesThatAreNotUTF8() async throws {
        try await TestServer.run { server in
            let client = server.client
            #expect(rawCreate(server.path + "/", [0x63, 0x61, 0x66, 0xe9]))
            #expect(rawCreate(server.path + "/", [0x63, 0x61, 0x66, 0xe8]))
            let files = try await client.list(server.path)
            #expect(Set(files.map(\.name)) == ["caf\u{FFFD}E9", "caf\u{FFFD}E8"])
            #expect(Set(files.map(\.id)).count == 2)
            for file in files {
                await #expect { try await client.delete(file) } throws: {
                    if case SFTPError.failure(let text) = $0 { text.contains("UTF-8") } else { false }
                }
                await #expect(throws: SFTPError.self) { try await client.read(file.path, limit: 10) }
                await #expect(throws: SFTPError.self) { try await client.rename(file.path, to: server.remote("x")) }
            }
            #expect(try await client.list(server.path).count == 2)
        }
    }

    /// `é` as one code point and as two: different files, but equal as Swift strings.
    @Test func namesThatLookEqual() async throws {
        try await TestServer.run { server in
            let client = server.client
            let (one, two) = ("\u{e9}", "e\u{301}")
            #expect(rawCreate(server.path + "/", Array(one.utf8)))
            #expect(rawCreate(server.path + "/", Array(two.utf8)))
            let files = try await client.list(server.path)
            #expect(files.count == 2)
            #expect(Set(files.map(\.id)).count == 2)
            #expect(Set(files).count == 2)
            let second = try #require(files.first { $0.name.utf8.elementsEqual(two.utf8) })
            try await client.delete(second)
            let rest = try await client.list(server.path)
            #expect(rest.count == 1 && rest.first?.name.utf8.elementsEqual(one.utf8) == true)
        }
    }
    #endif
}

#if os(Linux)
/// Makes a file with a name that is only bytes.
private func rawCreate(_ folder: String, _ name: [UInt8]) -> Bool {
    let path = (Array(folder.utf8) + name + [0]).map { CChar(bitPattern: $0) }
    let descriptor = creat(path, 0o600)
    return descriptor >= 0 && close(descriptor) == 0
}
#endif

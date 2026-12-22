import Foundation
import TernCore
import Testing

@testable import TernSSH

private let size = TerminalSize(columns: 80, rows: 24)

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct ShellTests {
    @Test func loginShellEchoAndResize() async throws {
        try await withServer(["AcceptEnv COLORTERM"]) { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: nil)
            try await shell.write(Array("stty size; echo \"$TERM/$COLORTERM/end\"\n".utf8))
            let first = try await shell.read(until: "xterm-256color/truecolor/end")
            #expect(first.contains("24 80"))
            await shell.resize(TerminalSize(columns: 132, rows: 43))
            try await shell.write(Array("stty size\n".utf8))
            _ = try await shell.read(until: "43 132")
            try await shell.write(Array("exit 5\n".utf8))
            _ = try await shell.readAll()
            #expect(await shell.waitForExit() == .code(5))
            await connection.close()
        }
    }

    @Test func refusedEnvironmentDoesNotMatter() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "echo \"<$COLORTERM>\"")
            #expect(String(decoding: try await shell.readAll(), as: UTF8.self) == "<>\r\n")
            await connection.close()
        }
    }

    @Test func terminalModes() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "stty -a")
            let modes = String(decoding: try await shell.readAll(), as: UTF8.self)
            #expect(modes.contains("erase = ^?"))
            #expect(modes.split(whereSeparator: { " \r\n;".contains($0) }).contains("iutf8"))
            await connection.close()
        }
    }

    @Test func sizeThatIsNotReadyIsCorrected() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: TerminalSize(columns: 0, rows: -3), command: "stty size")
            #expect(String(decoding: try await shell.readAll(), as: UTF8.self) == "1 1\r\n")
            await connection.close()
        }
    }

    @Test func exitCodeAndSignal() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let coded = try await connection.openShell(size: size, command: "exit 7")
            #expect(await coded.waitForExit() == .code(7))
            #expect(try await coded.read() == nil)
            let killed = try await connection.openShell(size: size, command: "kill -KILL $$")
            #expect(await killed.waitForExit() == .signal("KILL"))
            await connection.close()
        }
    }

    @Test func outputStaysReadableAfterTheExit() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(
                size: size, command: "head -c 1000000 /dev/zero | tr '\\0' 'a'; exit 3")
            // Nobody reads until the program is gone and the server closed the channel.
            #expect(await shell.waitForExit() == .code(3))
            _ = try await connection.run("true", outputLimit: 0, timeout: .seconds(10))
            let output = try await shell.readAll()
            #expect(output.count == 1_000_000)
            #expect(output.allSatisfy { $0 == UInt8(ascii: "a") })
            #expect(try await shell.read() == nil)
            await connection.close()
        }
    }

    @Test func writeAfterTheExitFails() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "true")
            _ = try await shell.readAll()
            await expectEventually { await sshError { try await shell.write([1]) } == .closedByServer }
            await connection.close()
        }
    }

    @Test func closeEndsTheProgram() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "echo ready; exec sleep 98765")
            _ = try await shell.read(until: "ready")
            await shell.close()
            #expect(try await shell.read() == nil)
            #expect(await sshError { try await shell.write([1]) } == .cancelled)
            #expect(await shell.waitForExit() != .code(0))
            try await expectEventually {
                try !runTool("/bin/ps", ["-axo", "args="]).output.contains("sleep 98765")
            }
            await connection.close()
        }
    }

    @Test func cancelledReadLosesNoOutput() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let echo = try await connection.openSubsystem("echo")
            for round in 0..<50 {
                let reader = Task { try await echo.read() }
                if round % 2 == 0 { await Task.yield() }
                reader.cancel()
                try await echo.write([UInt8(round)])
                if case .success(let bytes) = await reader.result {
                    #expect(bytes == [UInt8(round)])
                } else {
                    #expect(try await echo.read() == [UInt8(round)])
                }
            }
            await connection.close()
        }
    }

    @Test func secondReaderIsRefused() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let echo = try await connection.openSubsystem("echo")
            // The order of the two readers is not known, but exactly one of them must fail.
            async let first = sshError { try await echo.read() }
            async let second = sshError { try await echo.read() }
            try await Task.sleep(for: .milliseconds(200))
            try await echo.write([1])
            let errors = await [first, second]
            #expect(errors.count { $0 == nil } == 1)
            await connection.close()
        }
    }
}

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct ChannelTests {
    @Test func subsystem() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let sftp = try await connection.openSubsystem("sftp")
            // SSH_FXP_INIT with version 3. The answer is SSH_FXP_VERSION.
            try await sftp.write([0, 0, 0, 5, 1, 0, 0, 0, 3])
            let answer = try #require(try await sftp.read())
            #expect(answer.count > 8)
            #expect(Array(answer[4..<9]) == [2, 0, 0, 0, 3])
            await sftp.close()
            #expect(await sshError { try await connection.openSubsystem("unknown") } == .channelRefused)
            await connection.close()
        }
    }

    @Test func manyChannelsAtTheSameTime() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let first = try await connection.openShell(size: size, command: nil)
            let second = try await connection.openShell(size: size, command: nil)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for (index, shell) in [first, second].enumerated() {
                    group.addTask {
                        for round in 0..<20 {
                            try await shell.write(Array("echo \"s\(index)\" \"r\(round)\"\n".utf8))
                            _ = try await shell.read(until: "s\(index) r\(round)\r\n")
                        }
                    }
                }
                for number in 0..<5 {
                    group.addTask {
                        let result = try await connection.run(
                            "echo \(number)", outputLimit: 100, timeout: .seconds(20))
                        #expect(String(decoding: result.standardOutput, as: UTF8.self) == "\(number)\n")
                    }
                }
                group.addTask {
                    let big = try await connection.openSubsystem("big")
                    var count = 0
                    while let chunk = try await big.read() { count += chunk.count }
                    #expect(count == 52_428_800)
                }
                try await group.waitForAll()
            }
            await connection.close()
        }
    }

    @Test func serverRefusesATerminal() async throws {
        try await withServer(["PermitTTY no"]) { server in
            let connection = try await server.connect()
            #expect(
                await sshError { try await connection.openShell(size: size, command: nil) } == .channelRefused)
            // The connection is still good.
            _ = try await connection.run("true", outputLimit: 0, timeout: .seconds(10))
            await connection.close()
        }
    }

    @Test func serverRefusesMoreChannels() async throws {
        try await withServer(["MaxSessions 1"]) { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: nil)
            #expect(
                await sshError { try await connection.openShell(size: size, command: nil) } == .channelRefused)
            try await shell.write(Array("echo still \"alive\"\n".utf8))
            _ = try await shell.read(until: "still alive")
            await connection.close()
        }
    }

    @Test func channelAfterTheEndOfTheConnection() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            await connection.close()
            #expect(await sshError { try await connection.openShell(size: size, command: nil) } == .cancelled)
            #expect(await sshError { try await connection.openSubsystem("sftp") } == .cancelled)
        }
    }
}

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct RunTests {
    @Test func separatesTheOutputs() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let result = try await connection.run(
                "echo one; echo two >&2; echo three; exit 9", outputLimit: 100, timeout: .seconds(10))
            #expect(String(decoding: result.standardOutput, as: UTF8.self) == "one\nthree\n")
            #expect(String(decoding: result.standardError, as: UTF8.self) == "two\n")
            #expect(result.exitCode == 9)
            let killed = try await connection.run("kill -TERM $$", outputLimit: 100, timeout: .seconds(10))
            #expect(killed.exitCode == nil)
            // The command gets the end of its input at once, so this does not hang.
            let cat = try await connection.run("cat", outputLimit: 100, timeout: .seconds(10))
            #expect(cat == CommandResult(standardOutput: [], standardError: [], exitCode: 0))
            await connection.close()
        }
    }

    @Test func largeOutput() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let result = try await connection.run(
                "head -c 52428800 /dev/zero", outputLimit: 52_428_800, timeout: .seconds(60))
            #expect(result.standardOutput.count == 52_428_800)
            #expect(result.exitCode == 0)
            await connection.close()
        }
    }

    @Test func limits() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            // The limit counts both outputs together.
            let tooLarge = await sshError {
                try await connection.run(
                    "head -c 600 /dev/zero; head -c 600 /dev/zero >&2", outputLimit: 1199, timeout: .seconds(10))
            }
            #expect(tooLarge == .protocolError("The output of the command is larger than the limit."))
            _ = try await connection.run(
                "head -c 600 /dev/zero; head -c 600 /dev/zero >&2", outputLimit: 1200, timeout: .seconds(10))
            let endless = await sshError {
                try await connection.run("cat /dev/zero", outputLimit: 1_000_000, timeout: .seconds(10))
            }
            #expect(endless == .protocolError("The output of the command is larger than the limit."))

            let start = ContinuousClock.now
            let slow = await sshError {
                try await connection.run("sleep 30", outputLimit: 10, timeout: .milliseconds(300))
            }
            #expect(slow == .timedOut)
            #expect(ContinuousClock.now - start < .seconds(5))
            _ = try await connection.run("true", outputLimit: 0, timeout: .seconds(10))
            await connection.close()
        }
    }

    @Test func cancel() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let task = Task { try await connection.run("sleep 30", outputLimit: 10, timeout: .seconds(30)) }
            try await Task.sleep(for: .milliseconds(200))
            task.cancel()
            #expect(await sshError { try await task.value } == .cancelled)
            await connection.close()
        }
    }
}

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct FlowControlTests {
    /// The window of a channel, see `ConnectionHandler.didOpen`.
    private static let window = 2 * 1024 * 1024

    /// Waits until a number is larger than `minimum` and does not change for one second.
    private func standsStill(above minimum: Int, _ number: () async throws -> Int) async rethrows -> Bool {
        var last = -1
        var since = ContinuousClock.now
        return try await eventually(within: .seconds(60)) {
            let now = try await number()
            if now != last {
                last = now
                since = .now
            }
            return now > minimum && ContinuousClock.now - since > .seconds(1)
        }
    }

    /// `factor` is how much larger the encrypted packets of this producer are than the data in them.
    @Test(arguments: [("cat /dev/zero", 1.1), ("yes", 20)])
    func endlessOutputDoesNotFillTheMemory(_ command: String, _ factor: Double) async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: command)

            // Nobody reads. The server must stop when the window is full.
            let stopped = try await standsStill(above: Self.window) { try await connection.receivedByteCount() }
            #expect(stopped)
            #expect(try await Double(connection.receivedByteCount()) < Double(Self.window) * factor)

            // Other channels continue to work.
            let other = try await connection.run("echo hi", outputLimit: 100, timeout: .seconds(10))
            #expect(other.exitCode == 0)

            // A slow reader gets correct data, and the buffer stays small.
            var total = 0
            var largest = 0
            while total < 3 * Self.window {
                total += try #require(try await shell.read()).count
                largest = max(largest, try await shell.session.bufferedByteCount())
            }
            #expect(largest <= Self.window)
            await shell.close()
            await connection.close()
        }
    }

    /// The other direction: a server that does not read stops our writer.
    @Test func writerWaitsForASlowServer() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "stty raw -echo; echo ready; sleep 60")
            _ = try await shell.read(until: "ready")
            let counter = Counter()
            let writer = Task {
                while true {
                    try await shell.write(Array(repeating: 97, count: 65_536))
                    counter.next()
                }
            }
            // The window of OpenSSH for a terminal is 2 MiB. The writer must stop there.
            #expect(await standsStill(above: 16) { counter.value })
            #expect(counter.value < 64)
            writer.cancel()
            #expect(await sshError { try await writer.value } == .cancelled)
            await connection.close()
        }
    }
}

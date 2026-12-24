import Foundation
import TernCore
import TernKeys
import Testing

@testable import TernSSH

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct SignInTests {
    @Test(arguments: TestKeys.all)
    func userKey(_ key: TestKey) async throws {
        try await withServer(authorizedKeys: [key.line]) { server in
            let delegate = TestDelegate(credentials: [.key(key.key)])
            let connection = try await server.connect(delegate)
            let result = try await connection.run("echo hello", outputLimit: 100, timeout: .seconds(10))
            #expect(result == CommandResult(standardOutput: Array("hello\n".utf8), standardError: [], exitCode: 0))
            await connection.close()
            #expect(await connection.waitUntilClosed() == nil)
            // The delegate hears the real methods of the server, not a guess.
            #expect(delegate.events.last == .credential(available: [.publicKey], rejected: 0))
        }
    }

    @Test(arguments: TestKeys.all)
    func keyOnAnotherDevice(_ key: TestKey) async throws {
        try await withServer(authorizedKeys: [key.line]) { server in
            let external = try #require(
                SigningKey(publicKeyLine: key.line) { message in
                    try await Task.sleep(for: .milliseconds(200))
                    return try key.rawSignature(of: message)
                })
            // The time in which the user looks for the device does not count as a time without an answer.
            let connection = try await server.connect(TestDelegate(credentials: [.key(external)]))
            let result = try await connection.run("echo hello", outputLimit: 100, timeout: .seconds(10))
            #expect(result.standardOutput == Array("hello\n".utf8))
            await connection.close()
        }
    }

    @Test func deviceDoesNotSign() async throws {
        try await withServer { server in
            func error(_ sign: @escaping @Sendable ([UInt8]) async throws -> [UInt8]) async throws -> SSHError? {
                let key = try #require(SigningKey(publicKeyLine: TestKeys.ed25519.line, sign: sign))
                return await sshError { try await server.connect(TestDelegate(credentials: [.key(key)])) }
            }
            struct Other: Error {}
            #expect(try await error { _ in throw SSHError.cancelled } == .cancelled)
            #expect(try await error { _ in throw Other() } == .protocolError("The key could not create a signature."))
            // A wrong signature must not reach the server.
            guard case .protocolError? = try await error({ _ in Array(repeating: 1, count: 64) }) else {
                Issue.record("The engine accepted a wrong signature")
                return
            }
            #expect(!server.log.contains("Failed publickey"))
        }
    }

    @Test func endOfTheConnectionStopsTheDevice() async throws {
        try await withServer { server in
            let stopped = Counter()
            let started = Counter()
            let key = try #require(
                SigningKey(publicKeyLine: TestKeys.ed25519.line) { _ in
                    started.next()
                    do { try await Task.sleep(for: .seconds(60)) } catch { stopped.next() }
                    throw SSHError.cancelled
                })
            let attempt = Task { await sshError { try await server.connect(TestDelegate(credentials: [.key(key)])) } }
            await expectEventually { started.value == 1 }
            try server.signalSessions(SIGKILL)
            #expect(await attempt.value == .closedByServer)
            await expectEventually { stopped.value == 1 }
        }
    }

    @Test func refusedKeyThenGoodKey() async throws {
        try await withServer { server in
            let delegate = TestDelegate(credentials: [.key(TestKeys.all[1].key), .key(TestKeys.ed25519.key)])
            let connection = try await server.connect(delegate)
            await connection.close()
            #expect(
                delegate.events.suffix(2) == [
                    .credential(available: [.publicKey], rejected: 0),
                    .credential(available: [.publicKey], rejected: 1),
                ])
        }
    }

    @Test func allKeysRefused() async throws {
        try await withServer { server in
            let delegate = TestDelegate(credentials: [.key(TestKeys.all[1].key), .key(TestKeys.all[2].key)])
            let error = await sshError { try await server.connect(delegate) }
            #expect(error == .authenticationFailed(available: [.publicKey]))
        }
    }

    @Test func serverStopsAfterTooManyCredentials() async throws {
        try await withServer(["MaxAuthTries 2"]) { server in
            let delegate = TestDelegate(credential: { _ in .key(TestKeys.all[1].key) })
            let error = await sshError { try await server.connect(delegate) }
            #expect(error == .authenticationFailed(available: [.publicKey]))
        }
    }

    @Test func noCredential() async throws {
        try await withServer { server in
            let error = await sshError { try await server.connect(TestDelegate(credentials: [])) }
            #expect(error == .cancelled)
        }
    }

    @Test func passwordIsNeverSentToAServerThatDoesNotWantIt() async throws {
        // At this level the server writes every request that it gets.
        try await withServer(["LogLevel DEBUG1"]) { server in
            let error = await sshError { try await server.connect(TestDelegate(credentials: [.password("secret")])) }
            #expect(error == .authenticationFailed(available: [.publicKey]))
            #expect(server.log.contains("method none"))
            #expect(!server.log.contains("method password"))
        }
    }

    @Test func bannerIsCleanedAndArrivesBeforeTheQuestion() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("tern-banner-\(UUID().uuidString)")
        try "Hello\u{1b}[31m\u{202e} user\nSecond line\n".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        try await withServer(["Banner \(file.path)"]) { server in
            let delegate = TestDelegate()
            let connection = try await server.connect(delegate)
            await connection.close()
            let banner = try #require(
                delegate.events.firstIndex { if case .banner = $0 { true } else { false } })
            guard case .banner(let text) = delegate.events[banner] else { return }
            #expect(!text.unicodeScalars.contains { $0 != "\n" && UntrustedText.isUnsafe($0) })
            #expect(text.contains("\nSecond line"))
            #expect(delegate.events[(banner + 1)...].contains(.credential(available: [.publicKey], rejected: 0)))
        }
    }
}

/// These tests create a user, and only root can do this.
@Suite(.serialized, .enabled(if: SSHD.canCreateUsers, "Needs root on Linux to create a user."), .timeLimit(.minutes(2)))
struct PasswordTests {
    @Test func password() async throws {
        try await withTemporaryUser { name, password in
            try await withServer(["PasswordAuthentication yes"]) { server in
                let delegate = TestDelegate(credentials: [.password(password)])
                let connection = try await server.connect(user: name, delegate)
                let result = try await connection.run("id -un", outputLimit: 100, timeout: .seconds(10))
                #expect(String(decoding: result.standardOutput, as: UTF8.self) == name + "\n")
                await connection.close()
            }
        }
    }

    @Test func wrongPassword() async throws {
        try await withTemporaryUser { name, password in
            try await withServer(["PasswordAuthentication yes", "PubkeyAuthentication no"]) { server in
                let retry = TestDelegate(credentials: [.password("wrong"), .password(password)])
                let connection = try await server.connect(user: name, retry)
                await connection.close()
                #expect(retry.events.last == .credential(available: [.password], rejected: 1))

                let wrong = TestDelegate(credentials: [.password("wrong"), .password("also wrong")])
                let error = await sshError { try await server.connect(user: name, wrong) }
                #expect(error == .authenticationFailed(available: [.password]))
            }
        }
    }

    @Test func keyThenPassword() async throws {
        try await withTemporaryUser { name, password in
            let options = ["PasswordAuthentication yes", "AuthenticationMethods publickey,password"]
            try await withServer(options) { server in
                let delegate = TestDelegate(credentials: [.key(TestKeys.ed25519.key), .password(password)])
                let connection = try await server.connect(user: name, delegate)
                await connection.close()
                #expect(
                    delegate.events.suffix(2) == [
                        .credential(available: [.publicKey], rejected: 0),
                        .credential(available: [.password], rejected: 1),
                    ])
            }
        }
    }
}

@Suite(.serialized, .enabled(if: SSHD.hasPAM, "Needs root on Linux and an sshd with PAM."), .timeLimit(.minutes(2)))
struct KeyboardInteractiveTests {
    private let options = ["UsePAM yes", "KbdInteractiveAuthentication yes"]

    @Test func answers() async throws {
        try await withTemporaryUser { name, password in
            try await withServer(options) { server in
                let delegate = TestDelegate(credentials: [.keyboardInteractive]) { $0.prompts.map { _ in password } }
                let connection = try await server.connect(user: name, delegate)
                let result = try await connection.run("id -un", outputLimit: 100, timeout: .seconds(10))
                #expect(String(decoding: result.standardOutput, as: UTF8.self) == name + "\n")
                await connection.close()
                let challenges = delegate.events.compactMap { event in
                    if case .challenge(let challenge) = event { challenge } else { nil }
                }
                #expect(challenges.count == 1)
                #expect(challenges.first?.prompts.count == 1)
                #expect(challenges.first?.prompts.first?.isSecret == true)
                #expect(challenges.first?.prompts.first?.text.contains("assword") == true)
            }
        }
    }

    @Test func wrongAnswerThenGoodAnswer() async throws {
        try await withTemporaryUser { name, password in
            try await withServer(options) { server in
                let rounds = Counter()
                let delegate = TestDelegate(credential: { _ in .keyboardInteractive }) { challenge in
                    let round = rounds.next()
                    return challenge.prompts.map { _ in round == 1 ? "wrong" : password }
                }
                let connection = try await server.connect(user: name, delegate)
                await connection.close()
            }
        }
    }

    @Test func noAnswer() async throws {
        try await withTemporaryUser { name, _ in
            try await withServer(options) { server in
                let error = await sshError {
                    try await server.connect(user: name, TestDelegate(credentials: [.keyboardInteractive]))
                }
                #expect(error == .cancelled)
            }
        }
    }

    @Test func wrongNumberOfAnswers() async throws {
        try await withTemporaryUser { name, password in
            try await withServer(options) { server in
                let error = await sshError {
                    try await server.connect(
                        user: name, TestDelegate(credentials: [.keyboardInteractive]) { _ in [password, "more"] })
                }
                #expect(error == .protocolError("The number of answers is wrong."))
            }
        }
    }

    @Test func keyThenAnswers() async throws {
        try await withTemporaryUser { name, password in
            let options = options + ["AuthenticationMethods publickey,keyboard-interactive"]
            try await withServer(options) { server in
                let delegate = TestDelegate(credentials: [.key(TestKeys.ed25519.key), .keyboardInteractive]) {
                    $0.prompts.map { _ in password }
                }
                let connection = try await server.connect(user: name, delegate)
                await connection.close()
                #expect(
                    delegate.events.contains(.credential(available: [.keyboardInteractive], rejected: 1)))
            }
        }
    }
}

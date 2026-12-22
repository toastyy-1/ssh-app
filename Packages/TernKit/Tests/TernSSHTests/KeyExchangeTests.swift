import Crypto
import Foundation
import NIOCore
import NIOPosix
import TernCore
import Testing

@testable import NIOSSH
@testable import TernSSH

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct KeyExchangeTests {
    @Test(.enabled(if: SSHD.hasHybridKeyExchange, "Needs OpenSSH 9.9 or newer for mlkem768x25519-sha256."))
    func onlyHybrid() async throws {
        try await withServer(["KexAlgorithms mlkem768x25519-sha256"]) { server in
            let connection = try await server.connect()
            #expect(connection.security.keyExchange == "mlkem768x25519-sha256")
            #expect(connection.security.isPostQuantum)
            #expect(connection.security.cipher == "aes256-gcm@openssh.com")
            await connection.close()
        }
    }

    @Test(.enabled(if: SSHD.hasHybridKeyExchange, "Needs OpenSSH 9.9 or newer for mlkem768x25519-sha256."))
    func hybridIsTheFirstChoice() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            #expect(connection.security.isPostQuantum)
            await connection.close()
        }
    }

    @Test(arguments: ["curve25519-sha256", "ecdh-sha2-nistp384", "ecdh-sha2-nistp256", "ecdh-sha2-nistp521"])
    func onlyClassical(_ algorithm: String) async throws {
        try await withServer(["KexAlgorithms \(algorithm)"]) { server in
            let connection = try await server.connect()
            #expect(connection.security.keyExchange == algorithm)
            #expect(!connection.security.isPostQuantum)
            await connection.close()
        }
    }

    @Test func smallerCipher() async throws {
        try await withServer(["Ciphers aes128-gcm@openssh.com"]) { server in
            let connection = try await server.connect()
            #expect(connection.security.cipher == "aes128-gcm@openssh.com")
            await connection.close()
        }
    }

    @Test(arguments: ["KexAlgorithms diffie-hellman-group14-sha1", "Ciphers aes256-ctr", "HostKeyAlgorithms ssh-rsa"])
    func oldServer(_ option: String) async throws {
        try await withServer([option], hostKeyTypes: ["ed25519", "rsa"]) { server in
            let delegate = TestDelegate()
            #expect(await sshError { try await server.connect(delegate) } == .noCommonAlgorithm)
            #expect(delegate.events.isEmpty)
        }
    }

    @Test(arguments: [("ed25519", "ssh-ed25519"), ("ecdsa", "ecdsa-sha2-nistp256")])
    func hostKey(_ type: String, _ algorithm: String) async throws {
        try await withServer(hostKeyTypes: [type]) { server in
            let connection = try await server.connect()
            let key = connection.security.hostKey
            await connection.close()
            #expect(key.algorithm == algorithm)
            // Compare with the file and the fingerprint of OpenSSH.
            let path = server.directory.appendingPathComponent("host_\(type).pub").path
            let line = try String(contentsOfFile: path, encoding: .utf8)
            #expect(line.hasPrefix(key.publicKey + " "))
            let shown = try runTool("/usr/bin/ssh-keygen", ["-l", "-f", path]).output
            #expect(shown.split(separator: " ").contains(Substring(key.fingerprint)))
        }
    }

    @Test func untrustedHostKey() async throws {
        try await withServer { server in
            let delegate = TestDelegate(trust: { _ in false })
            #expect(await sshError { try await server.connect(delegate) } == .hostKeyRejected)
            // Nothing about the user went to the server.
            #expect(delegate.events.count == 1)
            #expect(!server.log.contains("user \(server.user)"))
        }
    }

    /// The server starts a new key exchange after every 64 KiB, while data goes in both directions.
    @Test func newKeyExchangesDuringATransfer() async throws {
        try await withServer(["RekeyLimit 64K"]) { server in
            let delegate = TestDelegate()
            let connection = try await server.connect(delegate)
            let echo = try await connection.openSubsystem("echo")
            let sent = (0..<4_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }
            async let writer: Void = {
                for start in stride(from: 0, to: sent.count, by: 10_007) {
                    try await echo.write(Array(sent[start..<min(start + 10_007, sent.count)]))
                }
            }()
            var received: [UInt8] = []
            while received.count < sent.count, let chunk = try await echo.read() { received += chunk }
            try await writer
            #expect(received == sent)
            #expect(delegate.trustQuestions == 1)
            #expect(connection.security.hostKey == delegate.events.compactMap(\.hostKey).first)
            await connection.close()
        }
    }

    /// A server that shows another key in a later key exchange is not the server that the user trusted.
    @Test func changedHostKeyInALaterKeyExchange() async throws {
        let loop = MultiThreadedEventLoopGroup.singleton.next()
        let first = NIOSSHPrivateKey(ed25519Key: .init()).publicKey
        let second = NIOSSHPrivateKey(ed25519Key: .init()).publicKey
        let delegate = TestDelegate()
        let handler = NIOLoopBoundBox.makeBoxSendingValue(
            ConnectionHandler(
                options: SSHOptions(endpoint: Endpoint(host: "example.com"), username: "user"), delegate: delegate,
                loop: loop, result: Pending()), eventLoop: loop)
        func validate(_ key: NIOSSHPublicKey) async throws {
            try await loop.flatSubmit {
                let promise = loop.makePromise(of: Void.self)
                handler.value.negotiated = NIOSSHNegotiatedAlgorithms(
                    keyExchange: "curve25519-sha256", hostKey: "ssh-ed25519", cipher: "aes256-gcm@openssh.com")
                handler.value.validateHostKey(hostKey: key, validationCompletePromise: promise)
                return promise.futureResult
            }.get()
        }
        try await validate(first)
        try await validate(first)
        #expect(await sshError { try await validate(second) } == .hostKeyRejected)
        #expect(delegate.trustQuestions == 1)
        try await loop.submit { handler.value.finish(nil) }.get()
    }
}

extension TestDelegate.Event {
    var hostKey: PresentedHostKey? {
        if case .trusts(let key) = self { key } else { nil }
    }
}

import Foundation
import TernCore
import TernKeys
import TernSSH
import Testing

@testable import Tern

@MainActor
struct ConnectionNegotiatorTests {
    private let vault = FakeVault()
    private let secrets = FakeSecrets()
    private let questions = QuestionQueue(pause: .zero)

    private func negotiator(_ host: Host) -> ConnectionNegotiator {
        ConnectionNegotiator(
            host: host, owner: UUID(), vault: vault, credentials: secrets, hardwareKeys: FakeHardwareKeys(),
            questions: questions)
    }

    private func known(_ key: PresentedHostKey, at host: Host) -> KnownHost {
        KnownHost(
            endpoint: host.endpoint, algorithm: key.algorithm, publicKey: key.publicKey, fingerprint: key.fingerprint)
    }

    /// Answers the next question.
    private func answer(_ answer: SessionQuestion.Answer?) async {
        await eventually("A question must appear") { questions.current != nil }
        questions.current?.answer(answer)
    }

    @Test func trustsAKnownKeyWithoutAQuestion() async {
        let host = Host.sample()
        vault.stored.knownHosts = [known(.sample(), at: host)]
        #expect(await negotiator(host).trusts(.sample()))
        #expect(questions.current == nil)
    }

    @Test func savesANewKeyBeforeItContinues() async {
        let host = Host.sample()
        async let result = negotiator(host).trusts(.sample())
        await answer(.trust)
        #expect(await result)
        #expect(vault.stored.knownHosts.map(\.publicKey) == [PresentedHostKey.sample().publicKey])
    }

    @Test func doesNotTrustAKeyThatItCannotSave() async {
        vault.failsToSave = true
        let negotiator = negotiator(.sample())
        async let result = negotiator.trusts(.sample())
        await answer(.trust)
        #expect(await result == false)
        #expect(negotiator.stopReason == .hostKeyNotSaved)
    }

    @Test func cancelMeansNoTrust() async {
        let negotiator = negotiator(.sample())
        async let result = negotiator.trusts(.sample())
        await answer(nil)
        #expect(await result == false)
        #expect(vault.stored.knownHosts.isEmpty)
        #expect(negotiator.stopReason == .failed(.hostKeyRejected))
    }

    @Test func neverAcceptsAChangedKey() async {
        let host = Host.sample()
        vault.stored.knownHosts = [known(.sample("AAAA"), at: host)]
        let negotiator = negotiator(host)
        async let result = negotiator.trusts(.sample("BBBB"))
        // Even an answer that the UI does not offer must not help.
        await answer(.trust)
        #expect(await result == false)
        #expect(negotiator.stopReason == .hostKeyChanged)
        #expect(vault.stored.knownHosts.map(\.publicKey) == [PresentedHostKey.sample("AAAA").publicKey])
    }

    @Test func lockedVaultIsNotAnUnknownServer() async {
        let host = Host.sample()
        vault.stored.knownHosts = [known(.sample(), at: host)]
        vault.isUnlocked = false
        async let result = negotiator(host).trusts(.sample())
        try? await Task.sleep(for: .milliseconds(50))
        #expect(questions.current == nil)
        vault.isUnlocked = true
        #expect(await result)
    }

    @Test func missingKeyStopsWithAReason() async {
        let negotiator = negotiator(.sample(authentication: .key(UUID())))
        #expect(await negotiator.nextCredential(available: [.publicKey], rejected: 0) == nil)
        #expect(negotiator.stopReason == .keyMissing)
    }

    /// Asks a negotiator for the credential of a server that uses a security key.
    private func signer(
        _ negotiator: ConnectionNegotiator
    ) async -> (@Sendable ([UInt8]) async throws -> [UInt8])? {
        guard case .key(let key)? = await negotiator.nextCredential(available: [.publicKey], rejected: 0),
            case .external(_, let sign) = key.storage
        else { return nil }
        return sign
    }

    private func hardwareRecord(publicKey: String = SoftwareKey.generateEd25519().publicKeyLine) -> KeyRecord {
        KeyRecord(
            name: "YubiKey", kind: .ed25519, publicKey: publicKey, fingerprint: "SHA256:a", confirmsEachUse: false,
            hardware: HardwareKey(manufacturer: 6, serialNumber: "12345678"))
    }

    @Test func securityKeySignsWhenTheServerAsks() async throws {
        // The Keychain has nothing for this key.
        secrets.keyWorks = false
        let record = hardwareRecord()
        vault.stored.keys = [record]
        let sign = try #require(await signer(negotiator(.sample(authentication: .key(record.id)))))
        #expect(questions.current == nil)
        async let signature = sign([1, 2, 3])
        await eventually("The sheet must appear") { questions.current != nil }
        guard case .hardwareKey(let request)? = questions.current?.kind else {
            Issue.record("Expected the question for the security key")
            return
        }
        #expect(request.key == record)
        #expect(request.message == [1, 2, 3])
        await answer(.signature([9]))
        #expect(try await signature == [9])
    }

    @Test func cancelledSecurityKeyStopsTheConnection() async throws {
        let record = hardwareRecord()
        vault.stored.keys = [record]
        let negotiator = negotiator(.sample(authentication: .key(record.id)))
        let sign = try #require(await signer(negotiator))
        let signature = Task { try await sign([1]) }
        await answer(nil)
        await #expect(throws: SSHError.cancelled) { try await signature.value }
        #expect(negotiator.stopReason == .failed(.cancelled))
    }

    @Test func damagedSecurityKeyStopsWithAReason() async {
        let record = hardwareRecord(publicKey: "ssh-ed25519 AAAA")
        vault.stored.keys = [record]
        let negotiator = negotiator(.sample(authentication: .key(record.id)))
        #expect(await negotiator.nextCredential(available: [.publicKey], rejected: 0) == nil)
        #expect(negotiator.stopReason == .keyUnavailable)
    }

    @Test func savesAPasswordOnlyAfterSuccess() async {
        let host = Host.sample()
        vault.stored.hosts = [host]
        let negotiator = negotiator(host)
        async let credential = negotiator.nextCredential(available: [.password], rejected: 0)
        await answer(.password("secret", save: true))
        guard case .password("secret")? = await credential else {
            Issue.record("Expected the password")
            return
        }
        #expect(secrets.passwords.isEmpty)
        negotiator.connectionDidOpen()
        #expect(secrets.passwords[host.id] == "secret")
        #expect(vault.stored.hosts.first?.authentication == .savedPassword)
    }

    @Test func forgetsAPasswordThatTheServerRefused() async {
        let host = Host.sample()
        let negotiator = negotiator(host)
        async let first = negotiator.nextCredential(available: [.password], rejected: 0)
        await answer(.password("wrong", save: true))
        _ = await first
        async let second = negotiator.nextCredential(available: [.password], rejected: 1)
        await answer(.password("right", save: false))
        _ = await second
        negotiator.connectionDidOpen()
        #expect(secrets.passwords.isEmpty)
    }

    /// The user edits the server while the connection to the old address is still open.
    @Test func savedPasswordOfAnotherAddressStaysHere() async {
        let host = Host.sample(authentication: .savedPassword)
        var edited = host
        edited.endpoint.host = "other.example.com"
        vault.stored.hosts = [edited]
        secrets.passwords[host.id] = "for the other server"
        async let credential = negotiator(host).nextCredential(available: [.password], rejected: 0)
        // It must ask, and not send the saved password.
        await answer(nil)
        #expect(await credential == nil)
    }

    @Test func usesTheSavedPassword() async {
        let host = Host.sample(authentication: .savedPassword)
        vault.stored.hosts = [host]
        secrets.passwords[host.id] = "secret"
        guard case .password("secret")? = await negotiator(host).nextCredential(available: [.password], rejected: 0)
        else {
            Issue.record("Expected the saved password")
            return
        }
    }

    @Test func refusesTheWrongNumberOfAnswers() async {
        let negotiator = negotiator(.sample())
        let challenge = SSHChallenge(
            name: "", instruction: "", prompts: [.init(text: "A", isSecret: true), .init(text: "B", isSecret: true)])
        async let answers = negotiator.answers(to: challenge)
        await answer(.responses(["one"]))
        #expect(await answers == nil)
    }
}

import Foundation
import TernCore
import TernKeys
import TernSSH

/// Answers the questions of one connection attempt with the vault, the Keychain and the user.
/// `@MainActor` is explicit, because a class with a `Sendable` protocol does not get the default isolation.
@MainActor
final class ConnectionNegotiator: SSHConnectionDelegate {
    /// A better explanation than the error of the connection, if there is one.
    private(set) var stopReason: EndReason?

    private let host: Host
    /// The connection that asks. The question queue uses it to cancel questions.
    private let owner: UUID
    private let vault: any HostVault
    private let credentials: any SignInSecrets
    private let hardwareKeys: any HardwareKeyReading
    private let questions: QuestionQueue

    private var plan: CredentialPlan
    private var acceptedKey: String?
    private var passwordToSave: String?
    private var banner: String?

    init(
        host: Host, owner: UUID, vault: any HostVault, credentials: any SignInSecrets,
        hardwareKeys: any HardwareKeyReading, questions: QuestionQueue
    ) {
        self.host = host
        self.owner = owner
        self.vault = vault
        self.credentials = credentials
        self.hardwareKeys = hardwareKeys
        self.questions = questions
        plan = CredentialPlan(authentication: host.authentication)
    }

    // MARK: Host key

    func trusts(_ key: PresentedHostKey) async -> Bool {
        // A re-key shows the same key again. It must work while the app is locked, and the first check was complete.
        if let acceptedKey, acceptedKey == key.publicKey { return true }
        guard await waitForVault() else { return false }
        switch vault.contents.status(ofHostKey: key.publicKey, at: host.endpoint) {
        case .trusted:
            acceptedKey = key.publicKey
            return true
        case .changed(let trusted):
            return await refuseChangedKey(key, trusted: trusted)
        case .unknown:
            guard case .trust? = await questions.ask(.trustNewHost(key), host: host, owner: owner) else {
                stopReason = .failed(.hostKeyRejected)
                return false
            }
            return await remember(key)
        }
    }

    /// There is no way to accept a changed key here.
    private func refuseChangedKey(_ key: PresentedHostKey, trusted: [KnownHost]) async -> Bool {
        stopReason = .hostKeyChanged
        _ = await questions.ask(.hostKeyChanged(key, trusted: trusted), host: host, owner: owner)
        return false
    }

    /// Saves the key before the connection continues.
    private func remember(_ key: PresentedHostKey) async -> Bool {
        // The user needed time. The app can be locked now, or a second connection can have saved a key.
        guard await waitForVault() else { return false }
        switch vault.contents.status(ofHostKey: key.publicKey, at: host.endpoint) {
        case .trusted: break
        case .changed(let trusted): return await refuseChangedKey(key, trusted: trusted)
        case .unknown:
            let record = KnownHost(
                endpoint: host.endpoint, algorithm: key.algorithm, publicKey: key.publicKey,
                fingerprint: key.fingerprint)
            do {
                try vault.update { $0.knownHosts.append(record) }
            } catch {
                stopReason = .hostKeyNotSaved
                return false
            }
        }
        acceptedKey = key.publicKey
        return true
    }

    // MARK: Sign-in

    func nextCredential(available: Set<SSHAuthMethod>, rejected: Int) async -> SSHCredential? {
        passwordToSave = nil
        while true {
            guard await waitForVault() else { return nil }
            switch plan.next(available: available) {
            case .key(let id):
                return await key(id)
            case .savedPassword:
                if isAccountCurrent, let password = try? await credentials.password(for: host.id) {
                    return .password(password)
                }
                plan.savedPasswordWasMissing()
            case .askPassword(let isRetry):
                let answer = await questions.ask(.password(isRetry: isRetry), host: host, owner: owner)
                guard case .password(let password, let save)? = answer else {
                    stopReason = .failed(.cancelled)
                    return nil
                }
                if save { passwordToSave = password }
                return .password(password)
            case .keyboardInteractive:
                return .keyboardInteractive
            case .stop:
                stopReason = .failed(.authenticationFailed(available: available))
                return nil
            }
        }
    }

    private func key(_ id: UUID) async -> SSHCredential? {
        guard let record = vault.contents.keys.first(where: { $0.id == id }) else {
            stopReason = .keyMissing
            return nil
        }
        if record.hardware != nil {
            let key = SigningKey(publicKeyLine: record.publicKey) { try await self.signature(of: $0, with: record) }
            if key == nil { stopReason = .keyUnavailable }
            return key.map { .key($0) }
        }
        guard let key = try? await credentials.signingKey(for: record) else {
            stopReason = .keyUnavailable
            return nil
        }
        return .key(key)
    }

    /// The user connects the security key now. The sheet does the work and shows the errors.
    private func signature(of message: [UInt8], with key: KeyRecord) async throws -> [UInt8] {
        guard await waitForVault() else { throw SSHError.cancelled }
        let request = HardwareKeyRequest(key: key, message: message, reader: hardwareKeys)
        guard case .signature(let signature)? = await questions.ask(.hardwareKey(request), host: host, owner: owner)
        else {
            stopReason = .failed(.cancelled)
            throw SSHError.cancelled
        }
        return signature
    }

    func answers(to challenge: SSHChallenge) async -> [String]? {
        guard await waitForVault() else { return nil }
        if isAccountCurrent, plan.answersWithSavedPassword(challenge),
            let password = try? await credentials.password(for: host.id)
        {
            return [password]
        }
        let answer = await questions.ask(.challenge(challenge), host: host, owner: owner)
        guard case .responses(let responses)? = answer, responses.count == challenge.prompts.count else {
            stopReason = .failed(.cancelled)
            return nil
        }
        return responses
    }

    func didReceiveBanner(_ text: String) async {
        banner = text
    }

    // MARK: After the sign-in

    /// The text that the server shows before the sign-in. It is already clean. Only the first call returns it.
    func takeBanner() -> String? {
        defer { banner = nil }
        return banner
    }

    /// Saves the password only after the server accepted it.
    func connectionDidOpen() {
        stopReason = nil
        guard let password = passwordToSave else { return }
        passwordToSave = nil
        guard vault.isUnlocked, isAccountCurrent, (try? credentials.savePassword(password, for: host.id)) != nil else { return }
        // A saved password has an effect only if the server record uses it.
        try? vault.update { contents in
            guard let index = contents.hosts.firstIndex(where: { $0.id == host.id }),
                contents.hosts[index].authentication == .askEveryTime
            else { return }
            contents.hosts[index].authentication = .savedPassword
        }
    }

    /// False if the user changed the address or the user of this server after the connection started. The saved
    /// password then belongs to another account, and this connection must not use or replace it.
    private var isAccountCurrent: Bool {
        guard let saved = vault.contents.hosts.first(where: { $0.id == host.id }) else { return false }
        return saved.endpoint == host.endpoint && saved.username == host.username
    }

    private func waitForVault() async -> Bool {
        do {
            try await vault.waitUntilUnlocked()
            return true
        } catch {
            stopReason = .vaultUnavailable
            return false
        }
    }
}

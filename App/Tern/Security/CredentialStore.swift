import CryptoKit
import Foundation
import LocalAuthentication
import TernCore
import TernKeys

/// Private keys and passwords. The public part of each key is a ``KeyRecord`` in the vault.
///
/// All functions that read or add a secret need an unlocked vault. If not, they throw ``VaultError/locked``.
final class CredentialStore {
    private let vault: Vault
    private var secrets: any SecretStore { vault.secrets }

    init(vault: Vault) {
        self.vault = vault
    }

    // MARK: - Keys

    /// Makes a key that cannot leave the Secure Enclave of this iPhone, and adds it to the vault.
    func createSecureEnclaveKey(name: String, confirmsEachUse: Bool) async throws -> KeyRecord {
        let context = try unlockedContext()
        guard SecureEnclave.isAvailable else { throw VaultError.secureEnclaveUnavailable }
        let key = try SecureEnclave.P256.Signing.PrivateKey(
            accessControl: DeviceAccess.signing(), authenticationContext: context
        )
        return try store(
            key.dataRepresentation, kind: .enclaveKey, name: name, keyKind: .secureEnclaveP256,
            publicKey: SigningKey(key).publicKeyLine, confirmsEachUse: confirmsEachUse
        )
    }

    /// Stores an imported or generated key, and adds it to the vault.
    func add(_ key: SoftwareKey, name: String, confirmsEachUse: Bool) async throws -> KeyRecord {
        _ = try unlockedContext()
        return try store(
            key.storageRepresentation, kind: .softwareKey, name: name, keyKind: key.kind,
            publicKey: key.publicKeyLine, confirmsEachUse: confirmsEachUse
        )
    }

    /// Adds a key that is on a security key. There is no secret to store.
    func add(_ key: FoundHardwareKey, name: String) throws -> KeyRecord {
        _ = try unlockedContext()
        guard !vault.contents.keys.contains(where: { $0.publicKey == key.publicKey }) else {
            throw MessageError("This key is already in Tern.")
        }
        guard let fingerprint = PublicKeyText.fingerprint(of: key.publicKey) else { throw VaultError.keyDamaged }
        let record = KeyRecord(
            name: name, kind: key.kind, publicKey: key.publicKey, fingerprint: fingerprint, confirmsEachUse: false,
            hardware: key.hardware)
        do {
            try vault.update { $0.keys.append(record) }
        } catch {
            throw VaultError.saveFailed
        }
        return record
    }

    func delete(_ record: KeyRecord) throws {
        // First the vault, then the secret. If the second step fails, the secret is an orphan and the next delete
        // removes it. In the other order the user would see a key that does not work.
        try vault.update { $0.keys.removeAll { $0.id == record.id } }
        try secrets.delete(secretKind(of: record), account: record.id.uuidString)
        try deleteOrphans()
    }

    /// Returns a key that signs without a dialog. The Face ID dialog, if necessary, appears during this call.
    /// Do not keep the result: use it for one connection. Throws ``VaultError/cancelled`` if the user says no.
    func signingKey(for record: KeyRecord) async throws -> SigningKey {
        let vaultContext = try unlockedContext()
        let context = record.confirmsEachUse ? LAContext() : vaultContext
        let reason = "Use the key “\(record.name)”"

        if record.kind == .secureEnclaveP256 {
            let handle = try read(.enclaveKey, account: record.id.uuidString, context: context)
            guard let handle else { throw VaultError.keyNotFound }
            let control = try DeviceAccess.signing()
            try await prompt { () async throws(AuthenticationError) in
                try await self.vault.prompts.authorizeSigning(context, control: control, reason: reason)
            }
            do {
                return SigningKey(
                    try SecureEnclave.P256.Signing.PrivateKey(
                        dataRepresentation: handle, authenticationContext: context
                    )
                )
            } catch {
                throw VaultError.keyDamaged
            }
        }

        if record.confirmsEachUse {
            try await prompt { () async throws(AuthenticationError) in
                try await self.vault.prompts.authenticate(context, reason: reason)
            }
        }
        defer { if record.confirmsEachUse { context.invalidate() } }
        guard let data = try read(.softwareKey, account: record.id.uuidString, context: context) else {
            throw VaultError.keyNotFound
        }
        do {
            return SigningKey(try SoftwareKey(storageRepresentation: data))
        } catch {
            throw VaultError.keyDamaged
        }
    }

    // MARK: - Passwords

    func savePassword(_ password: String, for host: Host.ID) throws {
        _ = try unlockedContext()
        do {
            try secrets.save(Data(password.utf8), kind: .password, account: host.uuidString)
        } catch {
            throw VaultError.saveFailed
        }
    }

    /// Returns nil if there is no saved password.
    func password(for host: Host.ID) async throws -> String? {
        let context = try unlockedContext()
        return try read(.password, account: host.uuidString, context: context).flatMap {
            String(data: $0, encoding: .utf8)
        }
    }

    func deletePassword(for host: Host.ID) throws {
        try secrets.delete(.password, account: host.uuidString)
        try deleteOrphans()
    }

    // MARK: - Private

    private func unlockedContext() throws(VaultError) -> LAContext {
        guard vault.state == .unlocked, let context = vault.context else { throw .locked }
        return context
    }

    private func secretKind(of record: KeyRecord) -> SecretKind {
        record.kind == .secureEnclaveP256 ? .enclaveKey : .softwareKey
    }

    private func store(
        _ secret: Data, kind: SecretKind, name: String, keyKind: KeyRecord.Kind, publicKey: String,
        confirmsEachUse: Bool
    ) throws -> KeyRecord {
        guard let fingerprint = PublicKeyText.fingerprint(of: publicKey) else { throw VaultError.keyDamaged }
        let record = KeyRecord(
            name: name, kind: keyKind, publicKey: publicKey, fingerprint: fingerprint, confirmsEachUse: confirmsEachUse
        )
        let account = record.id.uuidString
        do {
            try secrets.save(secret, kind: kind, account: account)
            try vault.update { $0.keys.append(record) }
        } catch {
            try? secrets.delete(kind, account: account)
            throw VaultError.saveFailed
        }
        return record
    }

    private func read(_ kind: SecretKind, account: String, context: LAContext) throws(VaultError) -> Data? {
        do {
            return try secrets.read(kind, account: account, context: context)
        } catch {
            switch error {
            case .cancelled: throw .cancelled
            case .deviceLocked: throw .deviceLocked
            case .unexpectedData: throw .keyDamaged
            case .status(let status): throw .unavailable(.storage("Keychain error \(status)"))
            }
        }
    }

    private func prompt(_ show: () async throws(AuthenticationError) -> Void) async throws(VaultError) {
        do {
            try await show()
        } catch {
            throw error == .cancelled ? .cancelled : .authenticationFailed
        }
        // The vault can lock while the dialog is on the screen.
        _ = try unlockedContext()
    }

    /// Removes secrets that have no record in the vault.
    private func deleteOrphans() throws {
        // While the vault is locked its contents are empty, and all secrets would look like orphans.
        guard vault.state == .unlocked else { return }
        let keys = Set(vault.contents.keys.map(\.id.uuidString))
        let hosts = Set(vault.contents.hosts.map(\.id.uuidString))
        for (kind, known) in [(SecretKind.softwareKey, keys), (.enclaveKey, keys), (.password, hosts)] {
            for account in try secrets.accounts(of: kind) where !known.contains(account) {
                try secrets.delete(kind, account: account)
            }
        }
    }
}

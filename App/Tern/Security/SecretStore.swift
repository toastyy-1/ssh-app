import Foundation
import LocalAuthentication
import Security

/// The kinds of secrets that the app keeps. The raw value is a part of the Keychain service name: do not change it.
nonisolated enum SecretKind: String, CaseIterable, Sendable {
    case vaultKey = "vault-key"
    case softwareKey = "software-key"
    case password = "password"
    /// The handle of a Secure Enclave key. It is useless without this device's enclave, and the enclave itself asks
    /// for user presence. For this reason the Keychain item does not need user presence.
    case enclaveKey = "enclave-key"

    var needsUserPresence: Bool { self != .enclaveKey }
}

nonisolated enum KeychainError: Error, Equatable {
    /// The phone is locked, so iOS does not give the item now. The item is not lost.
    case deviceLocked
    case cancelled
    case unexpectedData
    case status(OSStatus)
}

/// A store for small secrets. The app uses ``KeychainStore``; the unit tests use a store in memory.
protocol SecretStore: AnyObject {
    /// Adds the item or replaces it.
    func save(_ data: Data, kind: SecretKind, account: String) throws(KeychainError)
    /// Returns nil if there is no such item. Authenticate the context first. If not, iOS shows its dialog now and
    /// blocks the main thread.
    func read(_ kind: SecretKind, account: String, context: LAContext) throws(KeychainError) -> Data?
    /// Never shows a dialog.
    func contains(_ kind: SecretKind, account: String) throws(KeychainError) -> Bool
    /// Never shows a dialog.
    func accounts(of kind: SecretKind) throws(KeychainError) -> [String]
    func delete(_ kind: SecretKind, account: String) throws(KeychainError)
    func deleteAll() throws(KeychainError)
}

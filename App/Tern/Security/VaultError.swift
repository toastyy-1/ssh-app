import Foundation

nonisolated enum VaultError: Error, Equatable {
    /// The user closed the Face ID dialog for a key. Do not show an error.
    case cancelled
    /// Unlock the vault first.
    case locked
    case unavailable(Vault.VaultProblem)
    case authenticationFailed
    /// The phone is locked, so iOS does not give the data now.
    case deviceLocked
    case alreadyExists
    case saveFailed
    case eraseFailed
    /// The private key is not on this phone.
    case keyNotFound
    case keyDamaged
    case secureEnclaveUnavailable
}

nonisolated extension VaultError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .cancelled: "Cancelled."
        case .locked: "Tern is locked."
        case .unavailable: "Your data is not available."
        case .authenticationFailed: "iOS could not confirm that it is you. Try again."
        case .deviceLocked: "Your data is not available while the iPhone is locked."
        case .alreadyExists: "There is already data on this iPhone."
        case .saveFailed: "Tern could not save the change. Check the free space on your iPhone."
        case .eraseFailed: "Tern could not erase everything. Try again."
        case .keyNotFound: "The private key is not on this iPhone. Add a new key."
        case .keyDamaged: "Tern cannot read this private key. Add a new key."
        case .secureEnclaveUnavailable: "This device has no Secure Enclave. Use an Ed25519 key instead."
        }
    }
}

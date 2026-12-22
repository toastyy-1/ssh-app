import Foundation
import Observation
import TernCore
import TernKeys

/// The parts of the vault that a connection needs. Unit tests use a simple version without Face ID.
protocol HostVault: AnyObject {
    /// Empty while the vault is locked.
    var contents: VaultContents { get }
    var isUnlocked: Bool { get }
    func update(_ change: (inout VaultContents) -> Void) throws
    /// Waits until ``contents`` is readable. An empty list of known hosts must never look like "unknown server".
    func waitUntilUnlocked() async throws
}

/// The secrets for a sign-in. Each function can show Face ID.
protocol SignInSecrets: AnyObject {
    func signingKey(for record: KeyRecord) async throws -> SigningKey
    func password(for host: Host.ID) async throws -> String?
    func savePassword(_ password: String, for host: Host.ID) throws
}

extension CredentialStore: SignInSecrets {}

extension Vault: HostVault {
    var isUnlocked: Bool { state == .unlocked }

    func waitUntilUnlocked() async throws {
        for await state in Observations({ self.state }) {
            switch state {
            case .unlocked: return
            case .locked: continue
            case .empty, .unavailable: throw VaultNotAvailable()
            }
        }
        // The task was cancelled.
        throw CancellationError()
    }
}

nonisolated struct VaultNotAvailable: Error {}

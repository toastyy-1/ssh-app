import Foundation
import TernCore

/// Changes to the saved servers. It keeps the vault and the passwords in the Keychain consistent.
struct HostStore {
    let vault: Vault
    let credentials: CredentialStore?

    /// Saves the draft. The order of the steps matters: if one fails, no server has the password of another server.
    @discardableResult
    func save(_ draft: HostDraft) throws -> Host {
        guard var host = draft.makeHost() else { throw MessageError("Some values are not valid.") }
        let change = draft.passwordChange
        if draft.original?.authentication == .savedPassword, change != .keep {
            try keychain().deletePassword(for: host.id)
        }
        guard case .save(let password) = change else {
            try put(host)
            return host
        }
        // Until the Keychain has the password, the vault says "ask", so a failure here is harmless.
        let store = try keychain()
        host.authentication = .askEveryTime
        try put(host)
        try store.savePassword(password, for: host.id)
        host.authentication = .savedPassword
        try put(host)
        return host
    }

    /// Deletes the server and its password. The trusted key of the server stays, so a new entry for the same address
    /// is still protected.
    func delete(_ host: Host) throws {
        if host.authentication == .savedPassword { try keychain().deletePassword(for: host.id) }
        try vault.update { $0.hosts.removeAll { $0.id == host.id } }
    }

    func duplicate(_ host: Host) throws {
        let copy = host.duplicate(existingNames: vault.contents.hosts.map(\.displayName))
        try vault.update { $0.hosts.append(copy) }
    }

    func setFavourite(_ isFavourite: Bool, for host: Host) throws {
        try vault.update { contents in
            guard let index = contents.hosts.firstIndex(where: { $0.id == host.id }) else { return }
            contents.hosts[index].isFavourite = isFavourite
        }
    }

    private func put(_ host: Host) throws {
        try vault.update { contents in
            if let index = contents.hosts.firstIndex(where: { $0.id == host.id }) {
                var host = host
                // A session can connect while the editor is open.
                host.lastConnectedAt = contents.hosts[index].lastConnectedAt
                contents.hosts[index] = host
            } else {
                contents.hosts.append(host)
            }
        }
    }

    private func keychain() throws -> CredentialStore {
        guard let credentials else { throw MessageError("The Keychain is not available.") }
        return credentials
    }
}

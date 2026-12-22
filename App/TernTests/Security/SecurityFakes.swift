import Foundation
import LocalAuthentication
import Security

@testable import Tern

final class MemorySecretStore: SecretStore {
    struct Item: Equatable {
        var kind: SecretKind
        var account: String
        var data: Data
    }
    var items: [Item] = []
    /// If set, all functions throw this error.
    var error: KeychainError?
    /// The contexts of all reads, in order.
    var contexts: [LAContext] = []

    func save(_ data: Data, kind: SecretKind, account: String) throws(KeychainError) {
        try delete(kind, account: account)
        items.append(Item(kind: kind, account: account, data: data))
    }

    func read(_ kind: SecretKind, account: String, context: LAContext) throws(KeychainError) -> Data? {
        if let error { throw error }
        contexts.append(context)
        return items.first { $0.kind == kind && $0.account == account }?.data
    }

    func contains(_ kind: SecretKind, account: String) throws(KeychainError) -> Bool {
        try accounts(of: kind).contains(account)
    }

    func accounts(of kind: SecretKind) throws(KeychainError) -> [String] {
        if let error { throw error }
        return items.filter { $0.kind == kind }.map(\.account)
    }

    func delete(_ kind: SecretKind, account: String) throws(KeychainError) {
        if let error { throw error }
        items.removeAll { $0.kind == kind && $0.account == account }
    }

    func deleteAll() throws(KeychainError) {
        if let error { throw error }
        items = []
    }
}

final class FakeAuthenticator: Authenticator {
    var passcode = true
    var error: AuthenticationError?
    private(set) var promptCount = 0
    private(set) var visibleCount = 0
    private(set) var maximumVisibleCount = 0
    /// Runs while the dialog is "on the screen".
    var whilePrompting: () async -> Void = {}

    func hasPasscode() -> Bool { passcode }

    func authenticate(_ context: LAContext, reason: String) async throws(AuthenticationError) {
        try await show()
    }

    func authorizeSigning(
        _ context: LAContext, control: SecAccessControl, reason: String
    ) async throws(AuthenticationError) {
        try await show()
    }

    private func show() async throws(AuthenticationError) {
        promptCount += 1
        visibleCount += 1
        maximumVisibleCount = max(maximumVisibleCount, visibleCount)
        await whilePrompting()
        await Task.yield()
        visibleCount -= 1
        if let error { throw error }
    }
}

/// One simulated iPhone: the files, the Keychain and the user stay when the app starts again.
final class TestPhone {
    let secrets = MemorySecretStore()
    let user = FakeAuthenticator()
    let file: VaultFile
    var isUnlocked = true
    private(set) var erasedLocalData = false

    init() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tern-test-\(UUID().uuidString)")
        file = VaultFile(url: folder.appending(path: "vault.tern"))
    }

    func startApp() -> Vault {
        Vault(
            secrets: secrets, authenticator: user, file: file,
            isProtectedDataAvailable: { self.isUnlocked }, eraseLocalData: { self.erasedLocalData = true }
        )
    }

    func startAppWithNewVault() async throws -> Vault {
        let vault = startApp()
        try await vault.create()
        return vault
    }
}

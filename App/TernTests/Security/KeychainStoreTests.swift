#if canImport(UIKit)

import Foundation
import LocalAuthentication
import Testing

@testable import Tern

/// Uses the real Keychain of the simulator, with its own service name.
@Suite struct KeychainStoreTests {
    @Test func roundTrip() throws {
        let store = KeychainStore(servicePrefix: "test.\(UUID().uuidString)")
        defer { try? store.deleteAll() }
        #expect(try store.read(.password, account: "a", context: LAContext()) == nil)
        #expect(try !store.contains(.password, account: "a"))

        try store.save(Data("one".utf8), kind: .password, account: "a")
        try store.save(Data("two".utf8), kind: .password, account: "a")
        try store.save(Data("b".utf8), kind: .password, account: "b")
        try store.save(Data("handle".utf8), kind: .enclaveKey, account: "a")
        #expect(try store.read(.password, account: "a", context: LAContext()) == Data("two".utf8))
        #expect(try store.read(.enclaveKey, account: "a", context: LAContext()) == Data("handle".utf8))
        #expect(try store.contains(.password, account: "a"))
        #expect(try Set(store.accounts(of: .password)) == ["a", "b"])

        try store.delete(.password, account: "a")
        try store.delete(.password, account: "a")
        #expect(try store.accounts(of: .password) == ["b"])
        try store.deleteAll()
        #expect(try store.accounts(of: .password).isEmpty)
        #expect(try store.accounts(of: .enclaveKey).isEmpty)
    }

    @Test func vaultFileIsNotInTheBackup() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = VaultFile(url: folder.appending(path: "vault.tern"))
        defer { try? FileManager.default.removeItem(at: folder) }
        for text in ["one", "two"] {
            try file.write(Data(text.utf8))
            for url in [folder, file.url] {
                // A new URL value, because `URL` keeps old resource values.
                let values = try URL(filePath: url.path(percentEncoded: false))
                    .resourceValues(forKeys: [.isExcludedFromBackupKey])
                #expect(values.isExcludedFromBackup == true)
            }
        }
        #expect(try file.read() == Data("two".utf8))
    }
}

#endif

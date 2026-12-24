import Foundation
import TernCore
import TernKeys
import Testing

@testable import Tern

@Suite struct CredentialStoreTests {
    private let phone = TestPhone()

    private func unlocked() async throws -> (Vault, CredentialStore) {
        let vault = try await phone.startAppWithNewVault()
        return (vault, CredentialStore(vault: vault))
    }

    private func addHost(to vault: Vault) throws -> UUID {
        let host = Host(endpoint: Endpoint(host: "example.com"), username: "root")
        try vault.update { $0.hosts.append(host) }
        return host.id
    }

    @Test func passwords() async throws {
        let (vault, store) = try await unlocked()
        let host = try addHost(to: vault)
        #expect(try await store.password(for: host) == nil)
        try store.savePassword("pässwörd 🔑", for: host)
        let prompts = phone.user.promptCount
        #expect(try await store.password(for: host) == "pässwörd 🔑")
        // The vault is open, so the password does not need another Face ID.
        #expect(phone.user.promptCount == prompts)
        try store.savePassword("new", for: host)
        #expect(try await store.password(for: host) == "new")
        try store.deletePassword(for: host)
        #expect(try await store.password(for: host) == nil)
    }

    @Test func softwareKey() async throws {
        let (vault, store) = try await unlocked()
        let key = SoftwareKey.generateEd25519()
        let record = try await store.add(key, name: "Laptop", confirmsEachUse: false)
        #expect(vault.contents.keys == [record])
        #expect(record.publicKey == key.publicKeyLine)
        let prompts = phone.user.promptCount
        #expect(try await store.signingKey(for: record).publicKeyLine == key.publicKeyLine)
        #expect(phone.user.promptCount == prompts)

        try store.delete(record)
        #expect(vault.contents.keys.isEmpty)
        #expect(try phone.secrets.accounts(of: .softwareKey).isEmpty)
        await #expect(throws: VaultError.keyNotFound) { try await store.signingKey(for: record) }
    }

    @Test func hardwareKeyHasNoSecret() async throws {
        let (vault, store) = try await unlocked()
        let found = FoundHardwareKey(
            hardware: HardwareKey(manufacturer: 6, serialNumber: "12345678"), kind: .ed25519,
            publicKey: SoftwareKey.generateEd25519().publicKeyLine)
        let record = try store.add(found, name: "YubiKey")
        #expect(vault.contents.keys == [record])
        #expect(record.hardware == found.hardware)
        #expect(record.fingerprint.hasPrefix("SHA256:"))
        #expect(try phone.secrets.accounts(of: .softwareKey).isEmpty)
        #expect(throws: MessageError.self) { try store.add(found, name: "Again") }
        await #expect(throws: VaultError.keyNotFound) { try await store.signingKey(for: record) }
        try store.delete(record)
        #expect(vault.contents.keys.isEmpty)
        vault.lock()
        #expect(throws: VaultError.locked) { try store.add(found, name: "YubiKey") }
    }

    /// iOS cannot show Face ID above the NFC sheet.
    @Test func faceIDWaitsForASystemSheet() async throws {
        let (vault, store) = try await unlocked()
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: true)
        let prompts = phone.user.promptCount
        let (end, ender) = AsyncStream.makeStream(of: Void.self)
        let (start, starter) = AsyncStream.makeStream(of: Void.self)
        async let sheet: Void = vault.prompts.duringSystemSheet {
            starter.finish()
            for await _ in end {}
        }
        for await _ in start {}
        async let key = store.signingKey(for: record)
        try await Task.sleep(for: .milliseconds(50))
        #expect(phone.user.promptCount == prompts)
        ender.finish()
        try await sheet
        _ = try await key
        #expect(phone.user.promptCount == prompts + 1)
    }

    @Test func confirmedKeyAsksEachTimeWithItsOwnContext() async throws {
        let (vault, store) = try await unlocked()
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: true)
        let prompts = phone.user.promptCount
        for count in 1...2 {
            _ = try await store.signingKey(for: record)
            #expect(phone.user.promptCount == prompts + count)
            #expect(phone.secrets.contexts.last !== vault.context)
        }
        phone.user.error = .cancelled
        await #expect(throws: VaultError.cancelled) { try await store.signingKey(for: record) }
    }

    @Test func confirmedKeyDoesNotSurviveALock() async throws {
        let (vault, store) = try await unlocked()
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: true)
        phone.user.whilePrompting = { vault.lock() }
        await #expect(throws: VaultError.self) { try await store.signingKey(for: record) }
    }

    @Test func promptsWaitInLine() async throws {
        let (_, store) = try await unlocked()
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: true)
        let prompts = phone.user.promptCount
        phone.user.whilePrompting = { try? await Task.sleep(for: .milliseconds(5)) }
        async let first = store.signingKey(for: record)
        async let second = store.signingKey(for: record)
        async let third = store.signingKey(for: record)
        _ = try await (first, second, third)
        #expect(phone.user.promptCount == prompts + 3)
        #expect(phone.user.maximumVisibleCount == 1)
    }

    @Test func aLockedVaultGivesNothing() async throws {
        let (vault, store) = try await unlocked()
        let host = try addHost(to: vault)
        try store.savePassword("secret", for: host)
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: false)
        vault.lock()
        await #expect(throws: VaultError.locked) { try await store.password(for: host) }
        await #expect(throws: VaultError.locked) { try await store.signingKey(for: record) }
        #expect(throws: VaultError.locked) { try store.savePassword("x", for: host) }
        // The contents are empty now. This must not make the other secrets look like orphans.
        try store.deletePassword(for: UUID())
        #expect(try phone.secrets.accounts(of: .password) == [host.uuidString])
        #expect(try phone.secrets.accounts(of: .softwareKey) == [record.id.uuidString])
    }

    @Test func deleteRemovesOrphans() async throws {
        let (vault, store) = try await unlocked()
        let host = try addHost(to: vault)
        try store.savePassword("keep", for: host)
        try phone.secrets.save(Data(), kind: .password, account: "orphan")
        try phone.secrets.save(Data(), kind: .enclaveKey, account: "orphan")
        try store.deletePassword(for: UUID())
        #expect(try phone.secrets.accounts(of: .password) == [host.uuidString])
        #expect(try phone.secrets.accounts(of: .enclaveKey).isEmpty)
    }

    @Test func failedSaveLeavesNoSecret() async throws {
        let (vault, store) = try await unlocked()
        let folder = phone.file.url.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        await #expect(throws: VaultError.saveFailed) {
            try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: false)
        }
        #expect(vault.contents.keys.isEmpty)
        #expect(try phone.secrets.accounts(of: .softwareKey).isEmpty)
    }
}

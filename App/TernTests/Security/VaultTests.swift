import Foundation
import TernCore
import Testing

@testable import Tern

@Suite struct VaultTests {
    private let phone = TestPhone()

    @Test func startStates() {
        #expect(Vault.startState(hasPasscode: true, hasFile: false, hasKey: false) == .empty)
        #expect(Vault.startState(hasPasscode: true, hasFile: false, hasKey: true) == .empty)
        #expect(Vault.startState(hasPasscode: true, hasFile: false, hasKey: nil) == .empty)
        #expect(Vault.startState(hasPasscode: true, hasFile: true, hasKey: true) == .locked)
        #expect(Vault.startState(hasPasscode: true, hasFile: true, hasKey: nil) == .locked)
        #expect(Vault.startState(hasPasscode: true, hasFile: true, hasKey: false) == .unavailable(.keyMissing))
        for hasFile in [true, false] {
            for hasKey in [true, false, nil] {
                let state = Vault.startState(hasPasscode: false, hasFile: hasFile, hasKey: hasKey)
                #expect(state == .unavailable(.noPasscode))
            }
        }
    }

    @Test func createLockAndUnlockAfterRestart() async throws {
        let first = phone.startApp()
        #expect(first.state == .empty)
        try await first.create()
        #expect(first.state == .unlocked)
        try first.update { $0.snippets.append(Snippet(title: "a", command: "b")) }
        first.lock()
        #expect(first.state == .locked)
        #expect(first.contents == VaultContents())
        #expect(first.context == nil)

        let second = phone.startApp()
        #expect(second.state == .locked)
        try await second.unlock()
        #expect(second.state == .unlocked)
        #expect(second.contents.snippets.map(\.title) == ["a"])
    }

    @Test func createReplacesOldKeychainItems() async throws {
        try phone.secrets.save(Data([1]), kind: .vaultKey, account: "vault")
        try phone.secrets.save(Data([2]), kind: .password, account: "old")
        _ = try await phone.startAppWithNewVault()
        #expect(phone.secrets.items.map(\.kind) == [.vaultKey])
        #expect(phone.secrets.items.first?.data.count == 32)
    }

    @Test func createDoesNotReplaceAVault() async throws {
        let old = phone.startApp()
        let new = try await phone.startAppWithNewVault()
        try new.update { $0.snippets.append(Snippet(title: "a", command: "b")) }
        let saved = try phone.file.read()
        #expect(old.state == .empty)
        await #expect(throws: VaultError.alreadyExists) { try await old.create() }
        #expect(try phone.file.read() == saved)
        #expect(old.state == .locked)
    }

    @Test func cancelIsNotAnError() async throws {
        phone.user.error = .cancelled
        let vault = phone.startApp()
        try await vault.create()
        #expect(vault.state == .empty)
        #expect(phone.secrets.items.isEmpty)
        #expect(!phone.file.exists)

        phone.user.error = nil
        try await vault.create()
        vault.lock()
        phone.user.error = .cancelled
        try await vault.unlock()
        #expect(vault.state == .locked)
        phone.user.error = .failed
        await #expect(throws: VaultError.authenticationFailed) { try await vault.unlock() }
        #expect(vault.state == .locked)
    }

    @Test func parallelUnlocksShareOnePrompt() async throws {
        let vault = try await phone.startAppWithNewVault()
        vault.lock()
        let before = phone.user.promptCount
        async let first: Void = vault.unlock()
        async let second: Void = vault.unlock()
        async let third: Void = vault.unlock()
        _ = try await (first, second, third)
        #expect(vault.state == .unlocked)
        #expect(phone.user.promptCount == before + 1)
        try await vault.unlock()
        #expect(phone.user.promptCount == before + 1)
    }

    @Test func aLockDuringUnlockWins() async throws {
        let vault = try await phone.startAppWithNewVault()
        vault.lock()
        phone.user.whilePrompting = { vault.lock() }
        try await vault.unlock()
        #expect(vault.state == .locked)
        #expect(vault.context == nil)
        #expect(vault.contents == VaultContents())
    }

    @Test func damagedFileStaysAsItIs() async throws {
        _ = try await phone.startAppWithNewVault()
        var data = try phone.file.read()
        data[20] ^= 1
        try phone.file.write(data)

        let vault = phone.startApp()
        await #expect(throws: VaultError.unavailable(.damaged)) { try await vault.unlock() }
        #expect(vault.state == .unavailable(.damaged))
        // A `.locked` state here would make the lock screen ask for Face ID again and again.
        vault.refresh()
        #expect(vault.state == .unavailable(.damaged))
        #expect(throws: VaultError.locked) { try vault.update { $0.snippets = [] } }
        await #expect(throws: VaultError.alreadyExists) { try await vault.create() }
        #expect(try phone.file.read() == data)
        #expect(!phone.secrets.items.isEmpty)
    }

    @Test func newerVersion() async throws {
        _ = try await phone.startAppWithNewVault()
        var data = try phone.file.read()
        data[4] = 9
        try phone.file.write(data)
        let vault = phone.startApp()
        await #expect(throws: VaultError.unavailable(.newerVersion)) { try await vault.unlock() }
        #expect(vault.state == .unavailable(.newerVersion))
        #expect(try phone.file.read() == data)
    }

    @Test func missingKey() async throws {
        _ = try await phone.startAppWithNewVault()
        phone.secrets.items = []
        let vault = phone.startApp()
        vault.refresh()
        #expect(vault.state == .unavailable(.keyMissing))
    }

    @Test func aLockedPhoneIsNotAMissingKeyOrDamage() async throws {
        _ = try await phone.startAppWithNewVault()
        let items = phone.secrets.items
        phone.secrets.items = []
        phone.isUnlocked = false
        let vault = phone.startApp()
        vault.refresh()
        #expect(vault.state == .locked)
        await #expect(throws: VaultError.deviceLocked) { try await vault.unlock() }
        #expect(vault.state == .locked)

        phone.secrets.items = items
        phone.isUnlocked = true
        try await vault.unlock()
        #expect(vault.state == .unlocked)
    }

    @Test func removedPasscode() async throws {
        let vault = try await phone.startAppWithNewVault()
        phone.user.passcode = false
        phone.secrets.items = []
        vault.refresh()
        #expect(vault.state == .unavailable(.noPasscode))
        #expect(vault.context == nil)
        phone.user.passcode = true
        vault.refresh()
        #expect(vault.state == .unavailable(.keyMissing))
    }

    @Test func failedSaveKeepsTheOldContents() async throws {
        let vault = try await phone.startAppWithNewVault()
        try vault.update { $0.snippets.append(Snippet(title: "old", command: "")) }
        let old = vault.contents

        // Put a file where the folder must be, so that each write fails.
        let folder = phone.file.url.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        #expect(throws: VaultError.saveFailed) {
            try vault.update { $0.snippets.append(Snippet(title: "new", command: "")) }
        }
        #expect(vault.contents == old)
        #expect(vault.state == .unlocked)
    }

    @Test func eraseEverything() async throws {
        let vault = try await phone.startAppWithNewVault()
        try vault.eraseEverything()
        #expect(vault.state == .empty)
        #expect(vault.contents == VaultContents())
        #expect(phone.secrets.items.isEmpty)
        #expect(!phone.file.exists)
        #expect(phone.erasedLocalData)
        try await vault.create()
        #expect(vault.state == .unlocked)
    }

    @Test func eraseContinuesAfterAnError() async throws {
        let vault = try await phone.startAppWithNewVault()
        phone.secrets.error = .status(-1)
        #expect(throws: VaultError.eraseFailed) { try vault.eraseEverything() }
        #expect(!phone.file.exists)
        #expect(phone.erasedLocalData)
    }
}

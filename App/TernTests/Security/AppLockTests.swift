import Foundation
import TernCore
import TernKeys
import Testing

@testable import Tern

@Suite struct AppLockTests {
    private let phone = TestPhone()

    @Test func timer() {
        let start = ContinuousClock.now
        var timer = LockTimer()
        #expect(!timer.hasExpired(at: start, delay: .zero))
        timer.start(at: start)
        #expect(!timer.hasExpired(at: start + .seconds(59), delay: .seconds(60)))
        #expect(timer.hasExpired(at: start + .seconds(60), delay: .seconds(60)))
        timer.start(at: start + .seconds(50))
        #expect(timer.hasExpired(at: start + .seconds(60), delay: .seconds(60)))
        timer.stop()
        #expect(!timer.hasExpired(at: start + .seconds(600), delay: .seconds(60)))
    }

    /// A lock with a clock that the test moves by hand.
    private final class Fixture {
        var time = ContinuousClock.now
        var delay = Duration.seconds(60)
        var covers: [AppLock.Cover] = []
        private(set) var lock: AppLock!

        init(_ vault: Vault) {
            // The test can end before a task of the lock ends, so these references must be weak.
            lock = AppLock(
                vault: vault, lockDelay: { [weak self] in self?.delay ?? .zero },
                now: { [weak self] in self?.time ?? .now }
            )
            lock.showCover = { [weak self] in self?.covers.append($0) }
        }

        /// The same order of calls as iOS makes.
        func leave() {
            lock.sceneBecameInactive()
            lock.sceneEnteredBackground()
        }

        func comeBack() {
            lock.sceneBecameInactive()
            lock.sceneBecameActive()
        }
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    /// The time after Face ID in which the cover does not appear must be over.
    private func waitForPromptToSettle(_ vault: Vault) async throws {
        try await wait { !vault.prompts.isPrompting }
    }

    @Test func shortAndLongAbsence() async throws {
        let vault = try await phone.startAppWithNewVault()
        try await waitForPromptToSettle(vault)
        let fixture = Fixture(vault)
        fixture.lock.sceneBecameActive()

        fixture.leave()
        #expect(fixture.lock.isCovered)
        #expect(fixture.covers.last == .privacy)
        fixture.time += .seconds(30)
        fixture.comeBack()
        #expect(vault.state == .unlocked)
        #expect(!fixture.lock.isCovered)
        #expect(fixture.covers.last == AppLock.Cover.none)

        phone.user.error = .cancelled
        fixture.leave()
        fixture.time += .seconds(61)
        fixture.lock.sceneBecameInactive()
        // Locked already on the way back, before the content can be on the screen.
        #expect(vault.state == .locked)
        #expect(fixture.covers.last == .lockScreen)
        fixture.lock.sceneBecameActive()
        #expect(fixture.covers.last == .lockScreen)
    }

    @Test func immediateLock() async throws {
        let vault = try await phone.startAppWithNewVault()
        let fixture = Fixture(vault)
        fixture.delay = .zero
        fixture.lock.sceneBecameActive()
        fixture.leave()
        #expect(vault.state == .locked)
    }

    @Test func deviceLock() async throws {
        let vault = try await phone.startAppWithNewVault()
        let fixture = Fixture(vault)
        fixture.leave()
        #expect(vault.state == .unlocked)
        fixture.lock.deviceWillLock()
        #expect(vault.state == .locked)
    }

    @Test func faceIDStartsOnceForEachVisit() async throws {
        let vault = try await phone.startAppWithNewVault()
        vault.lock()
        phone.user.error = .cancelled
        let prompts = phone.user.promptCount
        let fixture = Fixture(vault)

        fixture.lock.sceneBecameActive()
        try await wait { !fixture.lock.isUnlocking }
        // The dialog itself makes the scene inactive and then active. That must not start it again.
        fixture.comeBack()
        fixture.comeBack()
        try await Task.sleep(for: .milliseconds(20))
        #expect(phone.user.promptCount == prompts + 1)
        #expect(fixture.lock.unlockMessage == nil)

        fixture.leave()
        fixture.comeBack()
        try await wait { !fixture.lock.isUnlocking }
        #expect(phone.user.promptCount == prompts + 2)

        phone.user.error = nil
        fixture.lock.unlock()
        try await wait { vault.state == .unlocked }
        #expect(fixture.covers.last == AppLock.Cover.none)
    }

    @Test func manualLockDoesNotStartFaceID() async throws {
        let vault = try await phone.startAppWithNewVault()
        let fixture = Fixture(vault)
        fixture.lock.sceneBecameActive()
        let prompts = phone.user.promptCount
        vault.lock()
        fixture.comeBack()
        try await Task.sleep(for: .milliseconds(20))
        #expect(phone.user.promptCount == prompts)
        #expect(fixture.covers.last == .lockScreen)
    }

    @Test func ourOwnPromptDoesNotShowTheCover() async throws {
        let vault = try await phone.startAppWithNewVault()
        try await waitForPromptToSettle(vault)
        let fixture = Fixture(vault)
        fixture.lock.sceneBecameActive()
        let store = CredentialStore(vault: vault)
        let record = try await store.add(.generateEd25519(), name: "Work", confirmsEachUse: true)

        phone.user.whilePrompting = {
            fixture.lock.sceneBecameInactive()
            #expect(!fixture.lock.isCovered)
        }
        _ = try await store.signingKey(for: record)
        #expect(!fixture.lock.isCovered)
        // The scene stays inactive: the user went to the app switcher. Then the cover must come.
        try await wait { fixture.lock.isCovered }
        #expect(fixture.covers.last == .privacy)
        // The background always has a cover.
        fixture.lock.sceneBecameActive()
        phone.user.whilePrompting = {
            fixture.lock.sceneEnteredBackground()
            #expect(fixture.lock.isCovered)
        }
        _ = try? await store.signingKey(for: record)
    }

    @Test func problemsCoverOpenSessions() async throws {
        let vault = try await phone.startAppWithNewVault()
        let fixture = Fixture(vault)
        fixture.lock.sceneBecameActive()
        phone.user.passcode = false
        fixture.comeBack()
        #expect(fixture.covers.last == .problem(.noPasscode))
        // While the state changes, the content must not be visible for a moment.
        let locked = try #require(fixture.covers.firstIndex(of: .lockScreen))
        #expect(!fixture.covers[locked...].contains(AppLock.Cover.none))
    }
}

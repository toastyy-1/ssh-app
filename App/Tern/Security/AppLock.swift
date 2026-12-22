import Foundation
import Observation

/// Decides when the vault locks and what covers the screen.
@Observable
final class AppLock {
    /// What the ``CoverWindow`` shows above all other views.
    nonisolated enum Cover: Equatable, Sendable {
        case none
        case privacy
        case lockScreen
        case problem(Vault.VaultProblem)
    }

    /// True when the app is not active. The privacy cover hides the content, for example in the app switcher.
    private(set) var isCovered = false
    /// The reason for the last failed attempt, or nil.
    private(set) var unlockMessage: String?
    private(set) var isUnlocking = false

    @ObservationIgnored let vault: Vault
    @ObservationIgnored var showCover: (Cover) -> Void = { _ in }

    private enum Phase { case active, inactive, background }
    @ObservationIgnored private var phase = Phase.active
    @ObservationIgnored private var timer = LockTimer()
    /// Face ID starts automatically once for each visit to the app. After a cancel the user must tap the button.
    /// Without this rule a cancel would show the dialog again and again, because the dialog itself makes the scene
    /// inactive and then active.
    @ObservationIgnored private var asksAutomatically = true
    @ObservationIgnored private let lockDelay: () -> Duration
    @ObservationIgnored private let now: () -> ContinuousClock.Instant

    /// The clock is `ContinuousClock`, because it also counts while the iPhone sleeps and because the user cannot
    /// change it. `SuspendingClock` stops during sleep, and `Date` follows the date setting.
    init(vault: Vault, lockDelay: @escaping () -> Duration, now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.vault = vault
        self.lockDelay = lockDelay
        self.now = now
        vault.stateDidChange = { [weak self] in self?.updateCover() }
        vault.prompts.isPromptingDidChange = { [weak self] in self?.updateCover() }
    }

    func sceneBecameActive() {
        phase = .active
        lockIfAwayTooLong()
        timer.stop()
        vault.refresh()
        updateCover()
        if asksAutomatically, vault.state == .locked { unlock() }
        asksAutomatically = false
    }

    /// iOS calls this in both directions: before the background and on the way back.
    func sceneBecameInactive() {
        phase = .inactive
        lockIfAwayTooLong()
        updateCover()
    }

    func sceneEnteredBackground() {
        phase = .background
        asksAutomatically = true
        if lockDelay() <= .zero { vault.lock() } else { timer.start(at: now()) }
        updateCover()
    }

    /// The iPhone itself locks. Do not wait for the delay.
    func deviceWillLock() {
        vault.lock()
        updateCover()
    }

    /// The button on the lock screen.
    func unlock() {
        guard !isUnlocking else { return }
        isUnlocking = true
        unlockMessage = nil
        Task {
            defer { isUnlocking = false }
            do {
                try await vault.unlock()
            } catch {
                unlockMessage = error.localizedDescription
            }
        }
    }

    private func lockIfAwayTooLong() {
        guard vault.state == .unlocked, timer.hasExpired(at: now(), delay: lockDelay()) else { return }
        vault.lock()
    }

    private func updateCover() {
        // Our own Face ID dialog also makes the scene inactive. A cover would only flash behind it.
        let covered = phase == .background || (phase == .inactive && !vault.prompts.isPrompting)
        if isCovered != covered { isCovered = covered }
        switch vault.state {
        // The lock screen has no user data, so it can also be in the app switcher.
        case .locked: showCover(.lockScreen)
        case .unavailable(let problem): showCover(.problem(problem))
        case .empty, .unlocked: showCover(covered ? .privacy : .none)
        }
    }
}

/// Measures how long the app was away.
nonisolated struct LockTimer {
    private var leftAt: ContinuousClock.Instant?

    /// Keeps the first time. A short look at the app switcher does not start the delay again.
    mutating func start(at time: ContinuousClock.Instant) {
        leftAt = leftAt ?? time
    }

    mutating func stop() {
        leftAt = nil
    }

    func hasExpired(at time: ContinuousClock.Instant, delay: Duration) -> Bool {
        guard let leftAt else { return false }
        return leftAt.duration(to: time) >= delay
    }
}

import Foundation
import LocalAuthentication
import Security

/// All Face ID and passcode dialogs of the app go through this object, and the NFC sheet too.
///
/// - iOS shows only one dialog at a time. If three sessions reconnect together, the second dialog would cancel the
///   first one. So the dialogs wait in a line.
/// - The dialog makes the scene inactive. ``AppLock`` must know that this is not the app switcher.
final class PromptCoordinator {
    let authenticator: any Authenticator
    /// True while a dialog is visible and for a short time after it.
    private(set) var isPrompting = false {
        didSet { if isPrompting != oldValue { isPromptingDidChange() } }
    }
    var isPromptingDidChange: () -> Void = {}

    /// iOS removes the dialog a moment before the scene becomes active again. Without this delay the privacy cover
    /// would flash after each Face ID.
    private let settleTime: Duration
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var current: LAContext?
    /// Increases when the vault locks. Dialogs from before the lock must not appear after it.
    private var generation = 0

    init(authenticator: any Authenticator, settleTime: Duration = .milliseconds(500)) {
        self.authenticator = authenticator
        self.settleTime = settleTime
    }

    func authenticate(_ context: LAContext, reason: String) async throws(AuthenticationError) {
        let started = generation
        await begin()
        defer { end() }
        guard started == generation, !Task.isCancelled else { throw .cancelled }
        current = context
        // If iOS must ask again later with this context, the dialog has a text too.
        context.localizedReason = reason
        try await authenticator.authenticate(context, reason: reason)
        guard started == generation else { throw .cancelled }
    }

    func authorizeSigning(
        _ context: LAContext, control: SecAccessControl, reason: String
    ) async throws(AuthenticationError) {
        let started = generation
        await begin()
        defer { end() }
        guard started == generation, !Task.isCancelled else { throw .cancelled }
        current = context
        context.localizedReason = reason
        try await authenticator.authorizeSigning(context, control: control, reason: reason)
        guard started == generation else { throw .cancelled }
    }

    /// Runs `work`, which shows another sheet of iOS, for example the one for NFC. Face ID waits until it ends.
    func duringSystemSheet<Result>(_ work: () async throws -> Result) async throws -> Result {
        let started = generation
        await begin()
        defer { end() }
        guard started == generation else { throw CancellationError() }
        try Task.checkCancellation()
        return try await work()
    }

    /// Removes the visible dialog and all dialogs that wait.
    func cancelAll() {
        generation += 1
        current?.invalidate()
    }

    private func begin() async {
        if isBusy {
            // `end()` gives the turn directly to the next waiter, so `isBusy` stays true.
            await withCheckedContinuation { waiters.append($0) }
        } else {
            isBusy = true
            isPrompting = true
        }
    }

    private func end() {
        current = nil
        if !waiters.isEmpty {
            waiters.removeFirst().resume()
            return
        }
        isBusy = false
        Task {
            try? await Task.sleep(for: settleTime)
            if !isBusy { isPrompting = false }
        }
    }
}

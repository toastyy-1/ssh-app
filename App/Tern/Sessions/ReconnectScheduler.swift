import Foundation

/// Tells the sessions when to try again: after a delay, but only while the app is on the screen, and at once when the
/// app or the network comes back.
final class ReconnectScheduler {
    private(set) var isForeground = true
    private var waiters: [UUID: Waiter] = [:]

    private struct Waiter {
        let continuation: CheckedContinuation<Void, Never>
        let timer: Task<Void, Never>
    }

    /// Returns when it is time for the next attempt, or when the task is cancelled.
    func wait(for delay: Duration) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                    return
                }
                let timer = Task {
                    guard (try? await Task.sleep(for: delay)) != nil else { return }
                    timeIsOver(id)
                }
                waiters[id] = Waiter(continuation: continuation, timer: timer)
            }
        } onCancel: {
            Task { @MainActor in self.resume(id) }
        }
    }

    func enteredForeground() {
        isForeground = true
        resumeAll()
    }

    func enteredBackground() {
        isForeground = false
    }

    func networkChanged() {
        if isForeground { resumeAll() }
    }

    private func timeIsOver(_ id: UUID) {
        // In the background the session keeps waiting. `enteredForeground` resumes it.
        if isForeground { resume(id) }
    }

    private func resumeAll() {
        for id in Array(waiters.keys) { resume(id) }
    }

    private func resume(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.timer.cancel()
        waiter.continuation.resume()
    }
}

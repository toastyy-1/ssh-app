import Foundation
import Synchronization

/// Brings progress from the network to the main actor, at most ten times each second. A fast transfer reports
/// thousands of times each second, and the screen does not need that.
nonisolated final class ProgressReporter: Sendable {
    private let last = Mutex<ContinuousClock.Instant?>(nil)
    private let receive: @MainActor @Sendable (UInt64, UInt64?) -> Void

    init(_ receive: @escaping @MainActor @Sendable (UInt64, UInt64?) -> Void) {
        self.receive = receive
    }

    func update(_ done: UInt64, _ total: UInt64?) {
        let now = ContinuousClock.now
        let isDue = last.withLock { last in
            if let time = last, now - time < .milliseconds(100), done != total { return false }
            last = now
            return true
        }
        guard isDue else { return }
        Task { @MainActor [receive] in receive(done, total) }
    }
}

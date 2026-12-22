import Foundation
import TernSSH
import Testing

@testable import Tern

struct ReconnectDelayTests {
    @Test func growsUntilThirtySeconds() {
        let delays = (1...8).map { ReconnectDelay.seconds(attempt: $0, jitter: 0.5) }
        #expect(delays == [1, 2, 4, 8, 16, 30, 30, 30])
    }

    @Test func jitterStaysInItsLimits() {
        #expect(ReconnectDelay.seconds(attempt: 3, jitter: 0) == 3)
        #expect(ReconnectDelay.seconds(attempt: 3, jitter: 1) == 5)
        #expect(ReconnectDelay.seconds(attempt: 100_000, jitter: 1) == 30)
        #expect(ReconnectDelay.seconds(attempt: 0, jitter: 0.5) == 1)
    }
}

@MainActor
struct ReconnectSchedulerTests {
    @Test func waitsForTheForeground() async {
        let scheduler = ReconnectScheduler()
        scheduler.enteredBackground()
        var isDone = false
        let task = Task {
            await scheduler.wait(for: .milliseconds(10))
            isDone = true
        }
        try? await Task.sleep(for: .milliseconds(80))
        #expect(!isDone)
        scheduler.networkChanged()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(!isDone)
        scheduler.enteredForeground()
        await task.value
        #expect(isDone)
    }

    @Test func aNewNetworkEndsTheWait() async {
        let scheduler = ReconnectScheduler()
        let task = Task { await scheduler.wait(for: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(20))
        scheduler.networkChanged()
        await task.value
    }

    @Test func cancellationEndsTheWait() async {
        let scheduler = ReconnectScheduler()
        let task = Task { await scheduler.wait(for: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(20))
        task.cancel()
        await task.value
    }
}

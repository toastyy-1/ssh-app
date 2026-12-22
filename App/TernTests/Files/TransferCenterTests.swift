import Foundation
import Testing

@testable import Tern

@Suite struct TransferCenterTests {
    /// A transfer that waits until the test opens the gate.
    private final class Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private(set) var started = 0

        func pass() async {
            started += 1
            await withCheckedContinuation { waiting.append($0) }
        }

        func openOne() {
            if !waiting.isEmpty { waiting.removeFirst().resume() }
        }
    }

    private func wait(until condition: () -> Bool) async {
        for _ in 0..<1000 where !condition() { await Task.yield() }
    }

    @Test func atMostTwoRunInOrder() async {
        let center = TransferCenter()
        let gate = Gate()
        let all = (1...4).map { number in
            center.add(name: "\(number)", direction: .upload) { _ in
                await gate.pass()
                return nil
            }
        }
        await wait { gate.started == 2 }
        #expect(all.map(\.state) == [.running, .running, .waiting, .waiting])

        gate.openOne()
        await wait { gate.started == 3 }
        #expect(all.map(\.state) == [.finished(nil), .running, .running, .waiting])

        center.cancel(all[1])
        await wait { gate.started == 4 }
        #expect(all.map(\.state) == [.finished(nil), .cancelled, .running, .running])

        for _ in 0..<3 { gate.openOne() }
        await wait { center.active.isEmpty }
        // The cancelled transfer ended later, but its state did not change.
        #expect(all.map(\.state) == [.finished(nil), .cancelled, .finished(nil), .finished(nil)])
        center.removeFinished()
        #expect(center.transfers.isEmpty)
    }

    @Test func failureHasATextAndCanRunAgain() async {
        let center = TransferCenter()
        var attempts = 0
        let transfer = center.add(name: "a", direction: .download) { _ in
            attempts += 1
            if attempts == 1 { throw MessageError("No space") }
            return URL(filePath: "/tmp/a")
        }
        await wait { !transfer.isActive }
        #expect(transfer.state == .failed("No space"))
        center.retry(transfer)
        await wait { !transfer.isActive }
        #expect(transfer.state == .finished(URL(filePath: "/tmp/a")))
    }
}

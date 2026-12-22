import Foundation
import Observation

/// One download or upload.
@Observable final class Transfer: Identifiable {
    enum Direction { case download, upload }

    enum State: Equatable {
        case waiting, running
        /// The local file, for a download.
        case finished(URL?)
        case failed(String)
        case cancelled
    }

    typealias Work = (ProgressReporter) async throws -> URL?

    let id = UUID()
    /// Already cleaned.
    let name: String
    let direction: Direction
    fileprivate(set) var state = State.waiting
    private(set) var completedBytes: UInt64 = 0
    private(set) var totalBytes: UInt64?
    @ObservationIgnored fileprivate let work: Work
    @ObservationIgnored fileprivate var task: Task<Void, Never>?

    init(name: String, direction: Direction, work: @escaping Work) {
        self.name = name
        self.direction = direction
        self.work = work
    }

    var isActive: Bool { state == .waiting || state == .running }

    /// Nil while the size is not known.
    var fraction: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(Double(completedBytes) / Double(totalBytes), 1)
    }

    fileprivate func report(_ done: UInt64, _ total: UInt64?) {
        // Reports can arrive in a different order. The bar must not go back.
        completedBytes = max(completedBytes, done)
        totalBytes = total
    }

    fileprivate func restart() {
        completedBytes = 0
        totalBytes = nil
        state = .waiting
    }
}

/// Runs downloads and uploads, at most two at the same time. It lives as long as the app, so a transfer continues when
/// the user closes the file browser.
@Observable final class TransferCenter {
    static let shared = TransferCenter()
    static let maximumRunning = 2

    /// The newest is first.
    private(set) var transfers: [Transfer] = []

    var active: [Transfer] { transfers.filter(\.isActive) }

    @discardableResult
    func add(name: String, direction: Transfer.Direction, work: @escaping Transfer.Work) -> Transfer {
        let transfer = Transfer(name: name, direction: direction, work: work)
        transfers.insert(transfer, at: 0)
        startNext()
        return transfer
    }

    func cancel(_ transfer: Transfer) {
        guard transfer.isActive else { return }
        transfer.state = .cancelled
        transfer.task?.cancel()
        startNext()
    }

    func retry(_ transfer: Transfer) {
        guard !transfer.isActive else { return }
        transfer.restart()
        startNext()
    }

    /// Removes the transfer from the list. A downloaded file stays.
    func remove(_ transfer: Transfer) {
        cancel(transfer)
        transfers.removeAll { $0 === transfer }
    }

    func removeFinished() {
        transfers.removeAll { !$0.isActive }
    }

    func removeAll() {
        transfers.forEach(cancel)
        transfers = []
    }

    private func startNext() {
        var free = Self.maximumRunning - transfers.count { $0.state == .running }
        // The oldest waits at the end of the list.
        for transfer in transfers.reversed() where free > 0 && transfer.state == .waiting {
            free -= 1
            start(transfer)
        }
    }

    private func start(_ transfer: Transfer) {
        transfer.state = .running
        let reporter = ProgressReporter { [weak transfer] in transfer?.report($0, $1) }
        transfer.task = Task {
            let result: Transfer.State
            do {
                result = .finished(try await transfer.work(reporter))
            } catch {
                result = ErrorText.isCancellation(error) ? .cancelled : .failed(ErrorText.message(for: error))
            }
            // If the user cancelled, `cancel` already set the state and started the next transfer. And after a retry,
            // the state belongs to a new task.
            guard !Task.isCancelled else { return }
            transfer.state = result
            startNext()
        }
    }
}

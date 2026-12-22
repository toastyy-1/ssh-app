import Synchronization

/// A result that arrives once, from the event loop to a waiting task.
///
/// It always ends: the first of "the event loop completes it" and "the waiting task is cancelled" wins. A NIO future
/// cannot do this, because `EventLoopFuture.get()` ignores the cancellation of the task.
final class Pending<Value: Sendable>: Sendable {
    private enum State {
        case empty
        case waiting(CheckedContinuation<Result<Value, SSHError>, Never>)
        case completed(Result<Value, SSHError>)
        case delivered
    }

    private let state = Mutex(State.empty)

    /// Returns false if the result has a value already, for example because the waiting task was cancelled. The caller
    /// must then clean up the value that nobody will receive.
    @discardableResult
    func complete(_ result: Result<Value, SSHError>) -> Bool {
        let (accepted, continuation) = state.withLock {
            state -> (Bool, CheckedContinuation<Result<Value, SSHError>, Never>?) in
            switch state {
            case .empty:
                state = .completed(result)
                return (true, nil)
            case .waiting(let continuation):
                state = .delivered
                return (true, continuation)
            case .completed, .delivered:
                return (false, nil)
            }
        }
        continuation?.resume(returning: result)
        return accepted
    }

    var isOpen: Bool {
        state.withLock { state in
            switch state {
            case .empty, .waiting: true
            case .completed, .delivered: false
            }
        }
    }

    /// Waits for the result. Call it once. If the task is cancelled, it throws `SSHError.cancelled` at once.
    func wait(onCancel: @escaping @Sendable () -> Void = {}) async throws(SSHError) -> Value {
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let completed = state.withLock { state -> Result<Value, SSHError>? in
                    guard case .completed(let result) = state else {
                        state = .waiting(continuation)
                        return nil
                    }
                    state = .delivered
                    return result
                }
                if let completed { continuation.resume(returning: completed) }
            }
        } onCancel: {
            if complete(.failure(.cancelled)) { onCancel() }
        }
        return try result.get()
    }
}

import Foundation

/// Runs `operation`, but waits at most `limit`. It returns on time even if the operation ignores cancellation, which a
/// task group cannot do.
nonisolated func firstResult<Value: Sendable>(
    within limit: Duration, _ operation: @escaping @Sendable () async -> Value
) async -> Value? {
    let (stream, continuation) = AsyncStream.makeStream(of: Value.self)
    let work = Task {
        continuation.yield(await operation())
        continuation.finish()
    }
    let timer = Task {
        try? await Task.sleep(for: limit)
        continuation.finish()
    }
    defer {
        work.cancel()
        timer.cancel()
    }
    for await value in stream { return value }
    return nil
}

import Foundation

/// The time between two attempts to reconnect: 1, 2, 4 ... 30 seconds, with a random part. The random part prevents
/// that many clients hit a server at the same moment after it restarts.
nonisolated enum ReconnectDelay {
    static let maximum: Double = 30

    /// - Parameters:
    ///   - attempt: 1 for the first attempt.
    ///   - jitter: a value in 0...1.
    static func seconds(attempt: Int, jitter: Double) -> Double {
        let exponent = Double(min(max(attempt, 1), 10) - 1)
        let base = min(pow(2, exponent), maximum)
        return min(base * (0.75 + 0.5 * min(max(jitter, 0), 1)), maximum)
    }

    static func duration(attempt: Int) -> Duration {
        .seconds(seconds(attempt: attempt, jitter: Double.random(in: 0...1)))
    }
}

import Synchronization
import TernCore

/// Tells the connection pool when a file browser stops to use its channel, so that the shared connection can close.
nonisolated final class TrackedChannel: ByteStreamChannel {
    private let channel: any ByteStreamChannel
    private let whenClosed: Mutex<(@Sendable () -> Void)?>

    init(_ channel: any ByteStreamChannel, whenClosed: @escaping @Sendable () -> Void) {
        self.channel = channel
        self.whenClosed = Mutex(whenClosed)
    }

    deinit { release() }

    func read() async throws -> [UInt8]? {
        do {
            guard let bytes = try await channel.read() else {
                release()
                return nil
            }
            return bytes
        } catch {
            release()
            throw error
        }
    }

    func write(_ bytes: [UInt8]) async throws {
        try await channel.write(bytes)
    }

    func close() async {
        await channel.close()
        release()
    }

    /// Only the first call has an effect.
    private func release() {
        let action = whenClosed.withLock { stored in
            let action = stored
            stored = nil
            return action
        }
        action?()
    }
}

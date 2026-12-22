import Foundation

/// Keeps the bytes for the server in order. One task writes them, so a slow network can never exchange two
/// keystrokes.
final class InputQueue {
    /// The emulator answers questions of the server through this queue too. A hostile server can ask without end and
    /// never read the answers. The limit prevents that this fills the memory.
    static let limit = 8 * 1024 * 1024
    private static let chunk = 32 * 1024

    private var pending: [UInt8] = []
    private let signal: AsyncStream<Void>
    private let signaller: AsyncStream<Void>.Continuation

    init() {
        (signal, signaller) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Returns false if the queue is full. Then it takes nothing, because a part of a command is worse than none.
    @discardableResult
    func append(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return true }
        guard pending.count + bytes.count <= Self.limit else { return false }
        pending += bytes
        signaller.yield()
        return true
    }

    func finish() {
        pending = []
        signaller.finish()
    }

    /// Writes until ``finish()``, or until the first error.
    func drain(into write: ([UInt8]) async throws -> Void) async rethrows {
        for await _ in signal {
            while !pending.isEmpty {
                let bytes = Array(pending.prefix(Self.chunk))
                pending.removeFirst(bytes.count)
                try await write(bytes)
            }
        }
    }
}

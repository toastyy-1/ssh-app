import NIOCore
import TernCore

/// The side of a channel that tasks use. It moves each call to the event loop.
///
/// It holds the connection, so a channel never loses its connection too early. If the last reference to this object
/// goes away, the channel closes.
final class SessionChannel: Sendable {
    private let connection: SSHConnection
    private let handler: NIOLoopBound<SessionHandler>
    private let loop: any EventLoop

    init(connection: SSHConnection, handler: NIOLoopBound<SessionHandler>, loop: any EventLoop) {
        self.connection = connection
        self.handler = handler
        self.loop = loop
    }

    deinit {
        // `connection` must live until the channel is closed. Then the server gets the close message.
        loop.execute { [handler, connection] in
            handler.value.close()
            withExtendedLifetime(connection) {}
        }
    }

    func read() async throws(SSHError) -> OutputChunk? {
        let chunk = Pending<OutputChunk?>()
        loop.execute { [handler] in handler.value.read(chunk) }
        return try await chunk.wait()
    }

    func write(_ bytes: [UInt8]) async throws(SSHError) {
        guard !bytes.isEmpty else { return }
        let done = Pending<Void>()
        loop.execute { [handler] in handler.value.write(bytes, done: done) }
        try await done.wait()
    }

    func finishWriting() {
        loop.execute { [handler] in handler.value.finishWriting() }
    }

    func resize(_ size: TerminalSize) {
        loop.execute { [handler] in handler.value.resize(size) }
    }

    func exit() async throws(SSHError) -> SSHShell.Exit {
        let exit = Pending<SSHShell.Exit>()
        loop.execute { [handler] in handler.value.whenExited(exit) }
        return try await exit.wait()
    }

    func close() async {
        let done = Pending<Void>()
        loop.execute { [handler] in
            handler.value.close()
            done.complete(.success(()))
        }
        try? await done.wait()
    }

    /// For tests of the flow control.
    func bufferedByteCount() async throws -> Int {
        try await loop.submit { [handler] in handler.value.bufferedByteCount }.get()
    }
}

/// A shell or a command in a terminal of the server.
///
/// If the last reference to this object goes away, the shell closes.
public final class SSHShell: ByteStreamChannel {
    let session: SessionChannel

    init(_ session: SessionChannel) {
        self.session = session
    }

    /// Waits for output. The standard output and the standard error arrive in one stream, in order of arrival.
    ///
    /// Returns nil after the last output, when the program ended or ``close()`` was called. Only one task may read at
    /// a time. If you cancel the task, no output gets lost.
    ///
    /// - Throws: ``SSHError``, after all output that arrived before the failure.
    public func read() async throws -> [UInt8]? {
        try await session.read()?.bytes
    }

    /// Returns when the data is on its way to the server. If the server does not take the data, this waits.
    ///
    /// If you cancel the task, this throws at once, but the server can still receive the data.
    ///
    /// - Throws: ``SSHError``
    public func write(_ bytes: [UInt8]) async throws {
        try await session.write(bytes)
    }

    /// Tells the program the new size of the terminal.
    public func resize(_ size: TerminalSize) async {
        session.resize(size)
    }

    /// How the program ended.
    public enum Exit: Hashable, Sendable {
        case code(Int)
        /// The name of the signal without `SIG`, for example `KILL`.
        case signal(String)
        /// The channel closed, and the server did not tell a reason.
        case unknown
    }

    /// Waits until the program ends. Read the output at the same time: a program that cannot write does not end.
    /// If you cancel the task, this returns `.unknown`.
    public func waitForExit() async -> Exit {
        (try? await session.exit()) ?? .unknown
    }

    /// Closes the terminal. The program gets the signal `HUP`. Output that nobody read is lost.
    public func close() async {
        await session.close()
    }
}

/// A subsystem as a byte stream. It drops the standard error, because that is not part of the protocol.
final class SubsystemChannel: ByteStreamChannel {
    private let session: SessionChannel

    init(_ session: SessionChannel) {
        self.session = session
    }

    func read() async throws -> [UInt8]? { try await session.read()?.bytes }
    func write(_ bytes: [UInt8]) async throws { try await session.write(bytes) }
    func close() async { await session.close() }
}

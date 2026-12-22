import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import TernCore

/// An open SSH connection to a server. It can carry many shells, commands and subsystems at the same time.
///
/// The connection closes when you call ``close()``, or when the last reference to it goes away. Shells and other
/// channels hold a reference.
public final class SSHConnection: Sendable {
    /// The event loops of all connections. Each connection stays on one of them.
    ///
    /// NIOSSH creates signatures on the event loop, and the Secure Enclave needs some milliseconds for each. Several
    /// loops make sure that a sign-in does not stop the typing in another session.
    ///
    /// NIOPosix uses BSD sockets on iOS too. So the code that runs on the phone is the code that the tests on Linux
    /// check.
    private static let eventLoops = MultiThreadedEventLoopGroup(numberOfThreads: 4)

    let handler: NIOLoopBound<ConnectionHandler>
    let loop: any EventLoop
    private let sharedSecurity: SharedSecurityInfo

    init(handler: NIOLoopBound<ConnectionHandler>, loop: any EventLoop, security: SharedSecurityInfo) {
        self.handler = handler
        self.loop = loop
        self.sharedSecurity = security
    }

    deinit {
        loop.execute { [handler] in handler.value.finish(nil) }
    }

    /// Opens a connection and signs in.
    ///
    /// If you cancel the task, this function throws `SSHError.cancelled` at once, also while a question to the
    /// delegate is open.
    ///
    /// - Throws: ``SSHError``
    public static func connect(
        _ options: SSHOptions, delegate: any SSHConnectionDelegate
    ) async throws -> SSHConnection {
        let loop = eventLoops.next()
        let result = Pending<SSHConnection>()
        let handler = NIOLoopBoundBox.makeBoxSendingValue(
            ConnectionHandler(options: options, delegate: delegate, loop: loop, result: result), eventLoop: loop)
        loop.execute { handler.value.start() }
        return try await result.wait { loop.execute { handler.value.finish(.cancelled) } }
    }

    /// The algorithms in use and the host key.
    public var security: SSHSecurityInfo { sharedSecurity.value }

    // MARK: Channels

    /// Starts the login shell, or `command` if it is not nil, in a terminal.
    ///
    /// - Throws: ``SSHError``
    public func openShell(size: TerminalSize, command: String?) async throws -> SSHShell {
        // Servers often refuse variables. That does not matter, so these requests want no reply.
        var requests: [any Sendable] = [
            SSHChannelRequestEvent.EnvironmentRequest(wantReply: false, name: "COLORTERM", value: "truecolor")
        ]
        if let language = ProcessInfo.processInfo.environment["LANG"] {
            requests.append(
                SSHChannelRequestEvent.EnvironmentRequest(wantReply: false, name: "LANG", value: language))
        }
        requests.append(
            SSHChannelRequestEvent.PseudoTerminalRequest(
                wantReply: true, term: "xterm-256color", terminalCharacterWidth: size.protocolColumns,
                terminalRowHeight: size.protocolRows, terminalPixelWidth: 0, terminalPixelHeight: 0,
                terminalModes: Self.terminalModes))
        if let command {
            requests.append(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true))
        } else {
            requests.append(SSHChannelRequestEvent.ShellRequest(wantReply: true))
        }
        return SSHShell(try await openSession(requests, replies: 2, errorOutput: .merge))
    }

    /// Runs a command without a terminal and collects its output. The command gets no input.
    ///
    /// - Parameters:
    ///   - outputLimit: The largest size of the standard output and the standard error together. If the output is
    ///     larger, this throws `SSHError.protocolError`.
    ///   - timeout: The limit for the complete call. Then this throws `SSHError.timedOut`.
    /// - Throws: ``SSHError``
    public func run(_ command: String, outputLimit: Int, timeout: Duration) async throws -> CommandResult {
        let result = try await withThrowingTaskGroup(of: CommandResult?.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await self.collectOutput(of: command, limit: outputLimit) }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            return try await group.next() ?? nil
        }
        guard let result else { throw Task.isCancelled ? SSHError.cancelled : SSHError.timedOut }
        return result
    }

    private func collectOutput(of command: String, limit: Int) async throws -> CommandResult {
        let session = try await openSession(
            [SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)], replies: 1,
            errorOutput: .separate)
        session.finishWriting()
        var result = CommandResult(standardOutput: [], standardError: [], exitCode: nil)
        do {
            while let chunk = try await session.read() {
                let size = result.standardOutput.count + result.standardError.count
                guard size + chunk.bytes.count <= limit else {
                    throw SSHError.protocolError("The output of the command is larger than the limit.")
                }
                if chunk.isErrorOutput {
                    result.standardError += chunk.bytes
                } else {
                    result.standardOutput += chunk.bytes
                }
            }
            if case .code(let code) = try await session.exit() { result.exitCode = code }
        } catch {
            await session.close()
            throw error
        }
        await session.close()
        return result
    }

    /// Opens a subsystem, for example `sftp`.
    ///
    /// - Throws: ``SSHError``
    public func openSubsystem(_ name: String) async throws -> any ByteStreamChannel {
        let request = SSHChannelRequestEvent.SubsystemRequest(subsystem: name, wantReply: true)
        return SubsystemChannel(try await openSession([request], replies: 1, errorOutput: .drop))
    }

    private func openSession(
        _ requests: [any Sendable], replies: Int, errorOutput: SessionHandler.ErrorOutput
    ) async throws(SSHError) -> SessionChannel {
        let opened = Pending<NIOLoopBound<SessionHandler>>()
        loop.execute { [handler] in
            let connection = handler.value
            connection.openSession(
                SessionHandler(
                    connection: connection, requests: requests, replies: replies, errorOutput: errorOutput,
                    opened: opened))
        }
        return SessionChannel(connection: self, handler: try await opened.wait(), loop: loop)
    }

    /// The modes that matter for a phone. The server chooses its defaults for all others.
    private static let terminalModes = SSHTerminalModes([
        .VERASE: 0x7f,
        // The kernel of the server deletes complete UTF-8 characters.
        SSHTerminalModes.Opcode(rawValue: 42): 1,  // IUTF8, RFC 8160
        .TTY_OP_ISPEED: 38400,
        .TTY_OP_OSPEED: 38400,
    ])

    // MARK: Life

    /// Checks whether the server still answers. Call this when the app comes back to the foreground.
    ///
    /// Returns false if there is no sign of life within `timeout`. The connection is then closed, and
    /// ``waitUntilClosed()`` gives `.connectionLost`.
    public func checkAlive(timeout: Duration) async -> Bool {
        let answer = Pending<Bool>()
        loop.execute { [handler] in handler.value.checkAlive(timeout: timeout, answer: answer) }
        return (try? await answer.wait()) ?? false
    }

    /// Closes the connection and everything on it.
    public func close() async {
        let done = Pending<SSHError?>()
        loop.execute { [handler] in
            handler.value.finish(nil)
            handler.value.whenEnded(done)
        }
        _ = try? await done.wait()
    }

    /// Waits for the end of the connection and returns the reason. Nil means that the app called ``close()``.
    /// If you cancel the task, it returns `.cancelled`, and the connection stays open.
    public func waitUntilClosed() async -> SSHError? {
        let end = Pending<SSHError?>()
        loop.execute { [handler] in handler.value.whenEnded(end) }
        do { return try await end.wait() } catch { return error }
    }

    /// For tests of the flow control.
    func receivedByteCount() async throws -> Int {
        try await loop.submit { [handler] in handler.value.receivedByteCount }.get()
    }
}

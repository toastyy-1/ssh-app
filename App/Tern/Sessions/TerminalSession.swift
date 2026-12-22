import Foundation
import Observation
import TernCore
import TernSSH

/// One terminal on one server. It owns the terminal view, so the scrollback stays when the screen closes.
@Observable
final class TerminalSession: Identifiable {
    nonisolated enum State: Equatable {
        case connecting
        case connected
        case reconnecting(attempt: Int)
        case ended(EndReason)
    }

    /// What a session needs from the session manager.
    struct Services {
        let pool: ConnectionPool
        let scheduler: ReconnectScheduler
        /// Waits until the vault is unlocked.
        let waitUntilUnlocked: () async throws -> Void
        /// The saved version of a server. The user can have changed the sign-in method after the session started.
        let currentVersion: (Host) -> Host
        let didConnect: (Host) -> Void
    }

    let id = UUID()
    let host: Host
    private(set) var state: State = .connecting
    /// The title from the server, cleaned. Empty if the server did not set one.
    private(set) var title = ""
    private(set) var security: SSHSecurityInfo?
    private(set) var connectedAt: Date?

    /// The emulator and its view.
    @ObservationIgnored let terminal: TerminalController

    @ObservationIgnored private let services: Services
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var shell: (any TerminalShell)?
    @ObservationIgnored private var input: InputQueue?
    @ObservationIgnored private var resizing: Task<Void, Never>?
    @ObservationIgnored private var sentSize: TerminalSize?
    /// The connection pool knows the present run by this value. Each run has a new one, so that a run which stops late
    /// cannot release the connection of the next run.
    @ObservationIgnored private var user = UUID()
    @ObservationIgnored private var wasConnected = false

    init(host: Host, terminal: TerminalController, services: Services) {
        self.host = host
        self.terminal = terminal
        self.services = services
        terminal.onInput = { [weak self] bytes in self?.write(bytes) }
        terminal.onResize = { [weak self] _ in self?.scheduleResize() }
        terminal.onTitle = { [weak self] title in
            self?.title = UntrustedText.singleLine(title, limit: 80)
        }
    }

    var hasEnded: Bool {
        if case .ended = state { true } else { false }
    }

    // MARK: Actions

    func start() {
        stopShell()
        user = UUID()
        state = .connecting
        task = Task { [user] in await run(as: user) }
    }

    /// Sends text from a snippet. It is cleaned, and it goes as one paste if the program supports that. A line break at
    /// the end runs the command.
    func send(_ text: String) {
        terminal.send(text)
    }

    func reconnect() {
        switch state {
        case .connecting, .connected: return
        case .reconnecting, .ended: start()
        }
    }

    /// Stops the attempt to connect or reconnect, but keeps the session and its text.
    func cancelConnecting() {
        end(.failed(.cancelled))
    }

    func close() {
        end(.closed)
        terminal.close()
    }

    private func end(_ reason: EndReason) {
        stopShell()
        state = .ended(reason)
        terminal.shellDidEnd()
    }

    private func stopShell() {
        task?.cancel()
        task = nil
        resizing?.cancel()
        input?.finish()
        input = nil
        if let shell {
            self.shell = nil
            Task { await shell.close() }
        }
        services.pool.release(user: user)
    }

    // MARK: Connection loop

    private enum Outcome {
        case ended(EndReason)
        /// The network failed. `after` is the life time of the connection, nil if there was none.
        case lost(after: Duration?)
    }

    private func run(as user: UUID) async {
        var attempt = 0
        while !Task.isCancelled {
            let outcome = await connectAndServe(as: user, isAutomatic: attempt > 0)
            // `end` and `start` cancel this task and set the state themselves.
            if Task.isCancelled { return }
            switch outcome {
            case .ended(let reason):
                state = .ended(reason)
                terminal.shellDidEnd()
                return
            case .lost(let life):
                // A connection that breaks again at once must not cause a fast loop.
                attempt = (life ?? .zero) > .seconds(10) ? 1 : attempt + 1
                state = .reconnecting(attempt: attempt)
                await services.scheduler.wait(for: ReconnectDelay.duration(attempt: attempt))
            }
        }
    }

    /// Connects, opens a shell and works until the shell ends.
    /// - Parameter isAutomatic: this is an automatic reconnect.
    private func connectAndServe(as user: UUID, isAutomatic: Bool) async -> Outcome {
        do {
            try await services.waitUntilUnlocked()
        } catch {
            return .ended(.vaultUnavailable)
        }
        let command: String?
        if let name = host.startup.tmuxSession, !name.isEmpty {
            guard let attach = ShellText.tmuxCommand(session: name) else { return .ended(.invalidTmuxName) }
            command = attach
        } else {
            command = nil
        }

        let link: SharedConnection
        do {
            link = try await services.pool.acquire(services.currentVersion(host), user: user)
        } catch {
            return outcome(of: error, isAutomatic: isAutomatic)
        }
        defer { services.pool.release(user: user, from: link) }
        guard !Task.isCancelled, let connection = link.connection else { return .ended(.closed) }

        let size = terminal.size
        let shell: any TerminalShell
        do {
            shell = try await connection.startShell(size: size, command: command)
        } catch {
            return link.isLost ? .lost(after: nil) : outcome(of: error, isAutomatic: isAutomatic)
        }
        if Task.isCancelled {
            await shell.close()
            return .ended(.closed)
        }
        // A command can change something on the server, so it never runs again without the user. With tmux there is no
        // start command, because the session can show a program that would take the text as input.
        let firstInput = isAutomatic || command != nil ? "" : host.startup.command
        return await serve(shell, size: size, link: link, security: connection.security, firstInput: firstInput)
    }

    private func serve(
        _ shell: any TerminalShell, size: TerminalSize, link: SharedConnection, security: SSHSecurityInfo,
        firstInput: String
    ) async -> Outcome {
        let start = ContinuousClock.now
        let input = InputQueue()
        self.shell = shell
        self.input = input
        self.security = security
        sentSize = size
        connectedAt = Date()
        terminal.shellWillStart(isFirst: !wasConnected, banner: link.takeBanner())
        wasConnected = true
        state = .connected
        services.didConnect(host)
        // The keyboard can have changed the size while the shell opened.
        scheduleResize()

        let writer = Task { try? await input.drain { try await shell.write($0) } }
        let error = await pump(shell, firstInput: firstInput, into: input)
        input.finish()
        writer.cancel()

        // A new run can already own these.
        if self.input === input {
            self.input = nil
            self.shell = nil
        }
        if Task.isCancelled { return .ended(.closed) }
        let result = await outcome(after: shell, error: error, link: link)
        await shell.close()
        if case .lost = result { return .lost(after: ContinuousClock.now - start) }
        return result
    }

    /// Moves the output to the screen. It reads the next part only after the screen has the last one, so the server
    /// must wait if the phone is slower.
    private func pump(_ shell: any TerminalShell, firstInput: String, into input: InputQueue) async -> (any Error)? {
        var firstInput = firstInput
        do {
            while let bytes = try await shell.read() {
                if Task.isCancelled { return nil }
                await terminal.feed(bytes)
                if !firstInput.isEmpty, !bytes.isEmpty {
                    // The first output shows that the shell is ready.
                    input.append(Array((firstInput + "\n").utf8))
                    firstInput = ""
                }
            }
            return nil
        } catch {
            return error
        }
    }

    // MARK: Why it ended

    private func outcome(after shell: any TerminalShell, error: (any Error)?, link: SharedConnection) async -> Outcome {
        if link.isLost { return .lost(after: nil) }
        if let error { return outcome(of: error, isAutomatic: false) }
        switch await firstResult(within: .seconds(2), { await shell.waitForExit() }) ?? .unknown {
        case .code(let code):
            return .ended(.exited(code))
        case .signal(let name):
            return .ended(.killed(signal: UntrustedText.singleLine(name, limit: 20)))
        case .unknown:
            // The shell stopped without an exit code. If the connection is gone too, that is the real reason.
            for _ in 0..<10 where !link.isClosed && !link.isLost { try? await Task.sleep(for: .milliseconds(50)) }
            if link.isLost { return .lost(after: nil) }
            if link.isClosed, let error = link.closeError { return outcome(of: error, isAutomatic: false) }
            return .ended(.exited(nil))
        }
    }

    private func outcome(of error: any Error, isAutomatic: Bool) -> Outcome {
        let failure = error as? ConnectionPool.Failure
        if let reason = failure?.reason { return .ended(reason) }
        let error = failure?.error ?? error as? SSHError ?? .connectionLost
        return Self.canRetry(error, isAutomatic: isAutomatic) ? .lost(after: nil) : .ended(.failed(error))
    }

    /// Only a network problem starts an automatic reconnect. A wrong password or a host key problem never does.
    static func canRetry(_ error: SSHError, isAutomatic: Bool) -> Bool {
        switch error {
        case .connectionLost: true
        // The session worked before, so the address is correct. The phone has no network yet, or the server restarts.
        case .cannotResolveHost, .connectionRefused, .networkUnreachable, .timedOut: isAutomatic
        case .hostKeyRejected, .noCommonAlgorithm, .authenticationFailed, .cancelled, .closedByServer,
            .channelRefused, .protocolError:
            false
        }
    }

    // MARK: Input and size

    /// While there is no shell, input is dropped. Tern must not send it later to a different prompt.
    private func write(_ bytes: [UInt8]) {
        input?.append(bytes)
    }

    /// The keyboard animation changes the size many times. The server gets only the last size.
    private func scheduleResize() {
        resizing?.cancel()
        resizing = Task {
            guard (try? await Task.sleep(for: .milliseconds(80))) != nil, let shell else { return }
            let size = terminal.size
            guard size != sentSize else { return }
            sentSize = size
            await shell.resize(size)
        }
    }
}

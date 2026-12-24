import Foundation
import Observation
import TernCore
import TernSFTP
import TernSSH

/// All open terminals of the app.
@Observable
final class SessionManager {
    private(set) var sessions: [TerminalSession] = []
    var active: TerminalSession?
    var isTerminalPresented = false

    @ObservationIgnored private let vault: Vault
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let questions: QuestionQueue
    @ObservationIgnored private let pool: ConnectionPool
    @ObservationIgnored private let scheduler = ReconnectScheduler()
    @ObservationIgnored private let network = NetworkMonitor()
    @ObservationIgnored private let backgroundTime = BackgroundTime()
    /// The demo mode for screenshots has no vault and no network.
    @ObservationIgnored private let isDemo: Bool

    convenience init(
        vault: Vault, credentials: CredentialStore, hardwareKeys: HardwareKeyReader, preferences: Preferences
    ) {
        #if DEBUG
        if DemoOpener.isEnabled {
            self.init(
                vault: vault, credentials: credentials, hardwareKeys: hardwareKeys, preferences: preferences,
                opener: DemoOpener(), isDemo: true)
            return
        }
        #endif
        self.init(
            vault: vault, credentials: credentials, hardwareKeys: hardwareKeys, preferences: preferences,
            opener: SSHOpener(), isDemo: false)
    }

    init(
        vault: Vault, credentials: CredentialStore, hardwareKeys: any HardwareKeyReading, preferences: Preferences,
        opener: any ConnectionOpening, isDemo: Bool
    ) {
        let questions = QuestionQueue()
        self.vault = vault
        self.preferences = preferences
        self.questions = questions
        self.isDemo = isDemo
        pool = ConnectionPool(
            opener: opener,
            makeDelegate: { host, owner in
                ConnectionNegotiator(
                    host: host, owner: owner, vault: vault, credentials: credentials, hardwareKeys: hardwareKeys,
                    questions: questions)
            },
            attemptDidEnd: { questions.cancel(owner: $0) }
        )
        network.onChange = { [scheduler, pool] in
            scheduler.networkChanged()
            pool.checkOpenConnections()
        }
    }

    // MARK: Questions

    /// The UI shows this as a sheet. Nil from the UI = the user closed the sheet, which cancels the question.
    var question: SessionQuestion? {
        get { questions.current }
        set { if newValue == nil { questions.cancelCurrent() } }
    }

    // MARK: Sessions

    /// Shows a new terminal and connects.
    @discardableResult
    func open(_ host: Host) -> TerminalSession {
        var host = host
        host.startup.tmuxSession = freeTmuxName(for: host)
        return add(host)
    }

    /// A new shell on the same connection.
    @discardableResult
    func duplicate(_ session: TerminalSession) -> TerminalSession {
        var host = session.host
        host.startup.tmuxSession = freeTmuxName(for: host)
        host.startup.command = ""
        return add(host)
    }

    func close(_ session: TerminalSession) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions.remove(at: index)
        session.close()
        if active?.id == session.id {
            active = sessions.isEmpty ? nil : sessions[min(index, sessions.count - 1)]
        }
        if sessions.isEmpty {
            isTerminalPresented = false
            backgroundTime.end()
        }
    }

    func closeAll() {
        for session in sessions { close(session) }
    }

    func isConnected(_ host: Host) -> Bool {
        pool.openKeys.contains(ConnectionPool.Key(host))
    }

    private func add(_ host: Host) -> TerminalSession {
        network.start()
        let session = TerminalSession(
            host: host,
            terminal: TerminalController(preferences: preferences),
            services: TerminalSession.Services(
                pool: pool,
                scheduler: scheduler,
                waitUntilUnlocked: { [vault, isDemo] in
                    if !isDemo { try await vault.waitUntilUnlocked() }
                },
                currentVersion: { [vault] host in
                    vault.contents.hosts.first { $0.id == host.id } ?? host
                },
                didConnect: { [weak self] in self?.noteConnection(to: $0) }
            )
        )
        sessions.append(session)
        active = session
        isTerminalPresented = true
        session.start()
        return session
    }

    /// Two terminals in one tmux session show the same picture. So the second terminal gets `name-2`, and so on. An
    /// ended session does not count, because the user wants to go back to the work in its tmux session.
    private func freeTmuxName(for host: Host) -> String? {
        let saved = vault.contents.hosts.first { $0.id == host.id } ?? host
        guard let name = saved.startup.tmuxSession, !name.isEmpty else { return nil }
        let used = sessions.filter { $0.host.id == host.id && !$0.hasEnded }.compactMap(\.host.startup.tmuxSession)
        return TmuxName.firstFree(name, used: used)
    }

    private func noteConnection(to host: Host) {
        guard vault.state == .unlocked else { return }
        try? vault.update { contents in
            guard let index = contents.hosts.firstIndex(where: { $0.id == host.id }) else { return }
            contents.hosts[index].lastConnectedAt = Date()
        }
    }

    // MARK: Files

    /// Uses the open connection, or connects first. The connection stays open until the client closes.
    func files(for host: Host) async throws -> SFTPClient {
        if !isDemo { try await vault.waitUntilUnlocked() }
        network.start()
        let user = UUID()
        let pool = pool
        let release: @Sendable () -> Void = { Task { @MainActor in pool.release(user: user) } }
        return try await withTaskCancellationHandler {
            do {
                let link = try await pool.acquire(host, user: user)
                guard let connection = link.connection else { throw SSHError.connectionLost }
                let channel = try await connection.openSubsystem("sftp")
                return try await SFTPClient(channel: TrackedChannel(channel, whenClosed: release))
            } catch {
                pool.release(user: user)
                throw (error as? ConnectionPool.Failure)?.error ?? error
            }
        } onCancel: {
            release()
        }
    }

    // MARK: App state

    func appBecameActive() {
        backgroundTime.end()
        scheduler.enteredForeground()
        pool.checkOpenConnections()
    }

    func appEnteredBackground() {
        scheduler.enteredBackground()
        if !sessions.isEmpty { backgroundTime.begin() }
    }
}

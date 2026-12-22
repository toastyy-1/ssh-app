import Foundation
import Observation
import TernCore
import TernSSH

/// One connection to one server, shared by its terminals and file browsers.
final class SharedConnection {
    let id = UUID()
    let key: ConnectionPool.Key
    fileprivate(set) var connection: (any TerminalConnection)?
    fileprivate(set) var isClosed = false
    /// The connection did not answer, so we closed it ourselves. For the sessions this is a lost connection.
    fileprivate(set) var isLost = false
    fileprivate(set) var closeError: SSHError?

    fileprivate var users: Set<UUID> = []
    fileprivate var attempt: Task<Void, any Error>?
    fileprivate var isChecking = false
    fileprivate var delegate: (any SSHConnectionDelegate)?

    fileprivate init(key: ConnectionPool.Key) {
        self.key = key
    }

    func takeBanner() -> String? {
        (delegate as? ConnectionNegotiator)?.takeBanner()
    }
}

/// Counts the users of each connection. The first user opens it and the last user closes it.
@Observable
final class ConnectionPool {
    /// The address is a part of the key. If the user edits a server, a new session must not use the old connection.
    nonisolated struct Key: Hashable, Sendable {
        let host: Host.ID
        let endpoint: Endpoint
        let username: String

        init(_ host: Host) {
            self.host = host.id
            endpoint = host.endpoint
            username = host.username
        }
    }

    nonisolated struct Failure: Error, Equatable {
        let error: SSHError
        /// A better explanation than the error, for example "the key was deleted".
        let reason: EndReason?
    }

    /// The servers with an open connection. The server list observes this.
    private(set) var openKeys: Set<Key> = []

    @ObservationIgnored private var links: [Key: SharedConnection] = [:]
    @ObservationIgnored private let opener: any ConnectionOpening
    @ObservationIgnored private let makeDelegate: (Host, UUID) -> any SSHConnectionDelegate
    /// Called when an attempt is over. Its open questions have no meaning after this.
    @ObservationIgnored private let attemptDidEnd: (UUID) -> Void

    init(
        opener: any ConnectionOpening,
        makeDelegate: @escaping (Host, UUID) -> any SSHConnectionDelegate,
        attemptDidEnd: @escaping (UUID) -> Void
    ) {
        self.opener = opener
        self.makeDelegate = makeDelegate
        self.attemptDidEnd = attemptDidEnd
    }

    /// Joins the open connection or attempt, or starts one. Throws ``Failure``.
    ///
    /// To stop early, call ``release(user:)``. This function then throws as soon as the attempt stops.
    func acquire(_ host: Host, user: UUID) async throws -> SharedConnection {
        let key = Key(host)
        let link: SharedConnection
        if let existing = links[key] {
            link = existing
        } else {
            link = startAttempt(to: host, key: key)
            links[key] = link
        }
        link.users.insert(user)
        do {
            try await link.attempt?.value
        } catch {
            release(user: user, from: link)
            throw error as? Failure ?? Failure(error: .cancelled, reason: nil)
        }
        guard link.users.contains(user) else { throw Failure(error: .cancelled, reason: nil) }
        return link
    }

    /// Removes the user from each connection.
    func release(user: UUID) {
        for link in Array(links.values) where link.users.contains(user) { release(user: user, from: link) }
    }

    func release(user: UUID, from link: SharedConnection) {
        guard link.users.remove(user) != nil, link.users.isEmpty else { return }
        remove(link)
        link.attempt?.cancel()
        attemptDidEnd(link.id)
        if let connection = link.connection, !link.isClosed {
            Task { await connection.close() }
        }
    }

    /// iOS can stop the network of a suspended app without a message. This finds the dead connections.
    func checkOpenConnections() {
        for link in Array(links.values) where !link.isChecking {
            guard let connection = link.connection else { continue }
            link.isChecking = true
            Task {
                let isAlive = await connection.checkAlive(timeout: .seconds(3))
                link.isChecking = false
                guard !isAlive, !link.isClosed else { return }
                link.isLost = true
                remove(link)
                await connection.close()
            }
        }
    }

    private func startAttempt(to host: Host, key: Key) -> SharedConnection {
        let link = SharedConnection(key: key)
        let delegate = makeDelegate(host, link.id)
        link.delegate = delegate
        let options = SSHOptions(endpoint: host.endpoint, username: host.username)
        link.attempt = Task { [opener] in
            do {
                let connection = try await opener.connect(options, delegate: delegate)
                attemptDidEnd(link.id)
                guard !link.users.isEmpty, !Task.isCancelled else {
                    await connection.close()
                    throw SSHError.cancelled
                }
                (delegate as? ConnectionNegotiator)?.connectionDidOpen()
                link.connection = connection
                openKeys.insert(key)
                watch(link, connection)
            } catch {
                attemptDidEnd(link.id)
                remove(link)
                let error = error as? SSHError ?? .cancelled
                throw Failure(error: error, reason: (delegate as? ConnectionNegotiator)?.stopReason)
            }
        }
        return link
    }

    private func watch(_ link: SharedConnection, _ connection: any TerminalConnection) {
        Task {
            link.closeError = await connection.waitUntilClosed()
            link.isClosed = true
            remove(link)
        }
    }

    /// The next user gets a new connection. The present users keep the link until they release it.
    private func remove(_ link: SharedConnection) {
        guard links[link.key] === link else { return }
        links[link.key] = nil
        openKeys.remove(link.key)
    }
}

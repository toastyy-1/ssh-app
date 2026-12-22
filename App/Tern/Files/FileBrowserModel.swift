import Foundation
import Observation
import TernCore
import TernSFTP

/// The connection, the current path and the options of one file browser. All folder screens share it.
@Observable final class FileBrowserModel {
    enum State: Equatable {
        case loading
        case loaded(home: String)
        case failed(String)
    }

    let host: Host
    private(set) var state = State.loading
    /// The folders above `/` on the navigation stack. The last one is on the screen.
    var path: [String] = []
    var order = FileOrder()
    /// Increases when the content of a folder changes, so that its screen loads again.
    private(set) var revisions: [String: Int] = [:]

    @ObservationIgnored private let connect: () async throws -> SFTPClient
    @ObservationIgnored private var client: SFTPClient?
    @ObservationIgnored private var connecting: Task<SFTPClient, any Error>?
    /// The number of actions that use the client now.
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var isClosed = false

    init(host: Host, connect: @escaping () async throws -> SFTPClient) {
        self.host = host
        self.connect = connect
    }

    /// Connects and opens the home folder. Call it again to try again.
    func start() async {
        isClosed = false
        if case .loaded = state { return }
        state = .loading
        do {
            let home = try await withClient { try await $0.home() }
            path = PathTrail.stack(for: home)
            state = .loaded(home: home)
        } catch {
            state = .failed(
                ErrorText.isCancellation(error) ? "You cancelled the connection." : ErrorText.message(for: error)
            )
        }
    }

    /// Call this when the browser closes. The connection to the server stays open as long as the client is open, so the
    /// last action closes the client. Transfers can thus continue without the browser.
    func close() {
        isClosed = true
        if case .loading = state { connecting?.cancel() }
        closeClientIfUnused()
    }

    func reopen() { isClosed = false }

    private func closeClientIfUnused() {
        guard isClosed, users == 0, let client else { return }
        self.client = nil
        Task { await client.close() }
    }

    func open(_ folder: String) {
        path = PathTrail.stack(for: folder)
    }

    func folderChanged(_ folder: String) {
        revisions[folder, default: 0] += 1
    }

    /// Runs an action on the file connection. If the connection closed while the app was in the background, this opens
    /// a new one and tries once more. Set `repeats` to false for an action that must not run twice.
    func withClient<Value: Sendable>(
        repeats: Bool = true, _ action: (SFTPClient) async throws -> Value
    ) async throws -> Value {
        users += 1
        defer {
            users -= 1
            closeClientIfUnused()
        }
        let first = try await currentClient()
        do {
            return try await action(first)
        } catch SFTPError.connectionClosed {
            if client === first { client = nil }
            guard repeats else { throw SFTPError.connectionClosed }
            return try await action(currentClient())
        }
    }

    private func currentClient() async throws -> SFTPClient {
        if let client { return client }
        // Several screens can ask at the same time. They must share one connection.
        if let connecting { return try await connecting.value }
        let task = Task { [connect] in try await connect() }
        connecting = task
        defer { connecting = nil }
        let new = try await task.value
        client = new
        return new
    }
}

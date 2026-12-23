import Foundation
import Observation

/// Looks for a newer build on the install page and starts its installation.
@Observable final class UpdateChecker {
    enum State: Equatable {
        case idle, checking, upToDate
        case available(UpdateInfo)
        case failed(String)
    }

    enum Installation { case notStarted, requested, impossible }

    private(set) var state = State.idle
    private(set) var installation = Installation.notStarted

    let installedVersion: String
    let installedBuild: Int

    var availableUpdate: UpdateInfo? {
        if case .available(let info) = state { info } else { nil }
    }

    @ObservationIgnored private let checksAutomatically: () -> Bool
    @ObservationIgnored private let load: @Sendable () async throws -> Data
    @ObservationIgnored private let openInstallLink: () async -> Bool
    @ObservationIgnored private let defaults: SettingsStore

    private static let lastCheckKey = "updates.lastCheck"
    private static let lastAnswerKey = "updates.lastAnswer"

    convenience init(preferences: Preferences) {
        self.init(
            checksAutomatically: { preferences.checksForUpdates },
            info: Bundle.main.infoDictionary ?? [:],
            defaults: .standard,
            load: { try await UpdateTransport.versionFile() },
            openInstallLink: { await UpdateTransport.openInstallLink() }
        )
    }

    /// For tests.
    init(
        checksAutomatically: @escaping () -> Bool, info: [String: Any], defaults: SettingsStore,
        load: @escaping @Sendable () async throws -> Data, openInstallLink: @escaping () async -> Bool
    ) {
        self.checksAutomatically = checksAutomatically
        self.load = load
        self.openInstallLink = openInstallLink
        self.defaults = defaults
        installedVersion = info["CFBundleShortVersionString"] as? String ?? "?"
        installedBuild = (info["CFBundleVersion"] as? String).flatMap { Int($0) } ?? 0

        // An update that was found before stays visible after a restart of the app, without a new request.
        if let answer = defaults.data(forKey: Self.lastAnswerKey), let info = try? UpdateInfo(json: answer),
            info.isNewer(than: installedBuild)
        {
            state = .available(info)
        }
    }

    /// The check that the user asks for.
    func check() async { await check(showsFailure: true) }

    /// Call this when the app becomes active. It does nothing unless the user turned on automatic checks, and it makes
    /// at most one request in 24 hours, also if the request fails.
    func checkAutomaticallyIfNeeded(now: Date = .now) async {
        guard checksAutomatically() else { return }
        if let last = defaults.object(forKey: Self.lastCheckKey) as? Date,
            (0..<UpdateChannel.automaticInterval).contains(now.timeIntervalSince(last))
        {
            return
        }
        await check(showsFailure: false, now: now)
    }

    func install() async {
        guard availableUpdate != nil else { return }
        installation = await openInstallLink() ? .requested : .impossible
    }

    private func check(showsFailure: Bool, now: Date = .now) async {
        guard state != .checking else { return }
        let previous = state
        state = .checking
        installation = .notStarted
        defaults.set(now, forKey: Self.lastCheckKey)
        do {
            let answer = try await load()
            let info = try UpdateInfo(json: answer)
            if info.isNewer(than: installedBuild) {
                defaults.set(answer, forKey: Self.lastAnswerKey)
                state = .available(info)
            } else {
                defaults.removeObject(forKey: Self.lastAnswerKey)
                state = .upToDate
            }
        } catch {
            state = showsFailure && !Self.isCancellation(error) ? .failed(Self.message(for: error)) : previous
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case UpdateTransport.Failure.notPublished:
            "No version of Tern is published yet."
        case let error as URLError where [.notConnectedToInternet, .dataNotAllowed].contains(error.code):
            "There is no internet connection."
        case is URLError:
            "The update page cannot be reached. Try again later."
        default:
            "The update page gave an answer that Tern does not understand."
        }
    }
}

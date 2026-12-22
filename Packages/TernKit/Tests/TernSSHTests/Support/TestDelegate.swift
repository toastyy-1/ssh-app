import Synchronization
import TernCore
import TernKeys

@testable import TernSSH

/// Answers with closures and notes every call.
final class TestDelegate: SSHConnectionDelegate {
    enum Event: Equatable {
        case trusts(PresentedHostKey)
        case credential(available: Set<SSHAuthMethod>, rejected: Int)
        case challenge(SSHChallenge)
        case banner(String)
    }

    private let trust: @Sendable (PresentedHostKey) async -> Bool
    private let credential: @Sendable (Int) async -> SSHCredential?
    private let answer: @Sendable (SSHChallenge) async -> [String]?
    private let recorded = Mutex<[Event]>([])

    /// By default it trusts every key and signs in with the Ed25519 test key.
    init(
        trust: @escaping @Sendable (PresentedHostKey) async -> Bool = { _ in true },
        credential: @escaping @Sendable (Int) async -> SSHCredential? = { $0 == 0 ? .key(TestKeys.ed25519.key) : nil },
        answer: @escaping @Sendable (SSHChallenge) async -> [String]? = { _ in nil }
    ) {
        self.trust = trust
        self.credential = credential
        self.answer = answer
    }

    /// Offers these credentials one after the other.
    convenience init(
        credentials: [SSHCredential], answer: @escaping @Sendable (SSHChallenge) async -> [String]? = { _ in nil }
    ) {
        self.init(credential: { $0 < credentials.count ? credentials[$0] : nil }, answer: answer)
    }

    var events: [Event] { recorded.withLock { $0 } }

    var trustQuestions: Int {
        events.count { if case .trusts = $0 { true } else { false } }
    }

    private func record(_ event: Event) { recorded.withLock { $0.append(event) } }

    func trusts(_ key: PresentedHostKey) async -> Bool {
        record(.trusts(key))
        return await trust(key)
    }

    func nextCredential(available: Set<SSHAuthMethod>, rejected: Int) async -> SSHCredential? {
        record(.credential(available: available, rejected: rejected))
        return await credential(rejected)
    }

    func answers(to challenge: SSHChallenge) async -> [String]? {
        record(.challenge(challenge))
        return await answer(challenge)
    }

    func didReceiveBanner(_ text: String) async {
        record(.banner(text))
    }
}

/// A door that stays closed until the test opens it. It ignores the cancellation of the waiting task, like a badly
/// written delegate.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        var arrivals = 0
    }
    private let state = Mutex(State())

    /// How many tasks came to the gate.
    var arrivals: Int { state.withLock { $0.arrivals } }

    func pass() async {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state in
                state.arrivals += 1
                if !state.isOpen { state.waiting.append(continuation) }
                return state.isOpen
            }
            if isOpen { continuation.resume() }
        }
    }

    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
}

final class Counter: Sendable {
    private let storage = Mutex(0)

    var value: Int { storage.withLock { $0 } }

    /// 1, 2, 3, ...
    @discardableResult
    func next() -> Int {
        storage.withLock { value in
            value += 1
            return value
        }
    }
}

extension SSHServer {
    func options(user: String? = nil) -> SSHOptions {
        SSHOptions(endpoint: Endpoint(host: "127.0.0.1", port: port), username: user ?? self.user)
    }

    func connect(
        user: String? = nil, _ delegate: TestDelegate = TestDelegate(),
        _ change: (inout SSHOptions) -> Void = { _ in }
    ) async throws -> SSHConnection {
        var options = options(user: user)
        change(&options)
        return try await SSHConnection.connect(options, delegate: delegate)
    }
}

extension ByteStreamChannel {
    /// Reads until the end of the stream.
    func readAll() async throws -> [UInt8] {
        var bytes: [UInt8] = []
        while let chunk = try await read() { bytes += chunk }
        return bytes
    }

    /// Reads until the text appears, and returns everything up to then.
    func read(until text: String) async throws -> String {
        var bytes: [UInt8] = []
        while let chunk = try await read() {
            bytes += chunk
            let all = String(decoding: bytes, as: UTF8.self)
            if all.contains(text) { return all }
        }
        throw ToolError(description: "The stream ended before \(text): \(String(decoding: bytes, as: UTF8.self))")
    }
}

/// The error of an operation, or nil if it succeeded.
func sshError(_ body: () async throws -> some Any) async -> SSHError? {
    do {
        _ = try await body()
        return nil
    } catch {
        return error as? SSHError ?? .protocolError("unexpected type: \(error)")
    }
}

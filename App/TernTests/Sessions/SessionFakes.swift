import Foundation
import Synchronization
import TernCore
import TernKeys
import TernSSH
import Testing

@testable import Tern

extension Host {
    static func sample(
        authentication: Authentication = .askEveryTime, tmux: String? = nil, command: String = ""
    ) -> Host {
        Host(
            endpoint: Endpoint(host: "server.example"), username: "ana", authentication: authentication,
            startup: Startup(tmuxSession: tmux, command: command))
    }
}

nonisolated extension PresentedHostKey {
    static func sample(_ body: String = "AAAA") -> PresentedHostKey {
        PresentedHostKey(algorithm: "ssh-ed25519", publicKey: "ssh-ed25519 \(body)", fingerprint: "SHA256:\(body)")
    }
}

final class FakeVault: HostVault {
    struct Failure: Error {}

    var stored = VaultContents()
    var isUnlocked = true
    var failsToSave = false
    var contents: VaultContents { isUnlocked ? stored : VaultContents() }

    func update(_ change: (inout VaultContents) -> Void) throws {
        guard isUnlocked, !failsToSave else { throw Failure() }
        change(&stored)
    }

    func waitUntilUnlocked() async throws {
        while !isUnlocked { try await Task.sleep(for: .milliseconds(5)) }
    }
}

final class FakeSecrets: SignInSecrets {
    struct Failure: Error {}

    var passwords: [Host.ID: String] = [:]
    var keyWorks = true

    func signingKey(for record: KeyRecord) async throws -> SigningKey {
        guard keyWorks else { throw Failure() }
        return SigningKey(SoftwareKey.generateEd25519())
    }

    func password(for host: Host.ID) async throws -> String? { passwords[host] }
    func savePassword(_ password: String, for host: Host.ID) throws { passwords[host] = password }
}

/// A security key that signs with a software key.
final class FakeHardwareKeys: HardwareKeyReading {
    var canUseNFC = true
    var found: FoundHardwareKey?
    var results: [Result<[UInt8], any Error>] = []
    private(set) var pins: [String?] = []

    func readKey(over connection: CardConnection) async throws -> FoundHardwareKey {
        guard let found else { throw HardwareKeyError.nothingConnected }
        return found
    }

    func sign(
        _ message: [UInt8], with key: KeyRecord, pin: String?, over connection: CardConnection
    ) async throws -> [UInt8] {
        pins.append(pin)
        return try results.removeFirst().get()
    }
}

/// Gives the prepared results in order. After the last one, each attempt fails with `timedOut`.
nonisolated final class FakeOpener: ConnectionOpening {
    private let results: Mutex<[Result<FakeConnection, SSHError>]>
    private let attempts = Mutex(0)

    init(_ results: [Result<FakeConnection, SSHError>]) { self.results = Mutex(results) }

    var count: Int { attempts.withLock { $0 } }

    func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> any TerminalConnection {
        attempts.withLock { $0 += 1 }
        let result = results.withLock { $0.isEmpty ? .failure(.timedOut) : $0.removeFirst() }
        return try result.get()
    }
}

/// Never completes an attempt until the task is cancelled.
nonisolated struct StuckOpener: ConnectionOpening {
    func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> any TerminalConnection {
        try? await Task.sleep(for: .seconds(60))
        throw SSHError.cancelled
    }
}

/// Accepts all, so that tests of the pool need no vault.
nonisolated struct SilentDelegate: SSHConnectionDelegate {
    func trusts(_ key: PresentedHostKey) async -> Bool { true }
    func nextCredential(available: Set<SSHAuthMethod>, rejected: Int) async -> SSHCredential? { nil }
    func answers(to challenge: SSHChallenge) async -> [String]? { nil }
    func didReceiveBanner(_ text: String) async {}
}

nonisolated final class FakeConnection: TerminalConnection {
    struct State {
        var commands: [String?] = []
        var isAlive = true
        var isClosed = false
        var closeError: SSHError?
    }

    let security = SSHSecurityInfo(keyExchange: "curve25519-sha256", cipher: "aes256-gcm", hostKey: .sample())
    let shell: FakeShell
    private let state = Mutex(State())
    private let end: AsyncStream<Void>
    private let ender: AsyncStream<Void>.Continuation

    init(shell: FakeShell = FakeShell()) {
        self.shell = shell
        (end, ender) = AsyncStream.makeStream(of: Void.self)
    }

    var commands: [String?] { state.withLock { $0.commands } }
    var isClosed: Bool { state.withLock { $0.isClosed } }
    func setAlive(_ isAlive: Bool) { state.withLock { $0.isAlive = isAlive } }

    func startShell(size: TerminalSize, command: String?) async throws -> any TerminalShell {
        state.withLock { $0.commands.append(command) }
        return shell
    }

    func openSubsystem(_ name: String) async throws -> any ByteStreamChannel { shell }
    func checkAlive(timeout: Duration) async -> Bool { state.withLock { $0.isAlive } }

    func waitUntilClosed() async -> SSHError? {
        for await _ in end {}
        return state.withLock { $0.closeError }
    }

    func close() async {
        state.withLock { $0.isClosed = true }
        shell.finish(.unknown)
        ender.finish()
    }

    /// The network fails.
    func lose() {
        state.withLock { $0.closeError = .connectionLost }
        shell.fail(.connectionLost)
        ender.finish()
    }
}

nonisolated final class FakeShell: TerminalShell {
    private let output: AsyncThrowingStream<[UInt8], any Error>
    private let printer: AsyncThrowingStream<[UInt8], any Error>.Continuation
    private let written = Mutex<[UInt8]>([])
    private let exit = Mutex<SSHShell.Exit>(.unknown)

    init() { (output, printer) = AsyncThrowingStream.makeStream(of: [UInt8].self) }

    var input: String { String(decoding: written.withLock { $0 }, as: UTF8.self) }

    func show(_ text: String) { printer.yield(Array(text.utf8)) }
    func fail(_ error: SSHError) { printer.finish(throwing: error) }

    func finish(_ exit: SSHShell.Exit) {
        self.exit.withLock { $0 = exit }
        printer.finish()
    }

    func read() async throws -> [UInt8]? {
        for try await bytes in output { return bytes }
        return nil
    }

    func write(_ bytes: [UInt8]) async throws { written.withLock { $0 += bytes } }
    func resize(_ size: TerminalSize) async {}
    func waitForExit() async -> SSHShell.Exit { exit.withLock { $0 } }
    func close() async { printer.finish() }
}

/// Waits until the condition is true. Fails after five seconds.
func eventually(
    _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) async {
    for _ in 0..<1000 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record(comment, sourceLocation: sourceLocation)
}

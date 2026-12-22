#if DEBUG
import Foundation
import Synchronization
import TernCore
import TernSSH

/// A server in memory for UI tests and screenshots. Start the app with `-uitest-demo`. It does not exist in release
/// builds and it never uses the network.
///
/// Special addresses show the questions: `new.…` a new host key, `password.…` a password, `code.…` a code.
nonisolated struct DemoOpener: ConnectionOpening {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-uitest-demo") }

    static let hostKey = PresentedHostKey(
        algorithm: "ssh-ed25519",
        publicKey: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl",
        fingerprint: "SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU"
    )

    func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> any TerminalConnection {
        try await Task.sleep(for: .milliseconds(300))
        let address = options.endpoint.host
        if address.hasPrefix("new.") {
            guard await delegate.trusts(Self.hostKey) else { throw SSHError.hostKeyRejected }
        } else if address.hasPrefix("password.") {
            guard await delegate.nextCredential(available: [.password], rejected: 0) != nil else {
                throw SSHError.cancelled
            }
        } else if address.hasPrefix("code.") {
            let challenge = SSHChallenge(
                name: "", instruction: "Two-factor sign-in",
                prompts: [.init(text: "Verification code:", isSecret: false)]
            )
            guard await delegate.answers(to: challenge) != nil else { throw SSHError.cancelled }
        }
        return DemoConnection(host: address, user: options.username)
    }
}

nonisolated final class DemoConnection: TerminalConnection {
    let security = SSHSecurityInfo(
        keyExchange: "mlkem768x25519-sha256", cipher: "aes256-gcm@openssh.com", hostKey: DemoOpener.hostKey)
    private let host: String
    private let user: String
    private let closed: AsyncStream<Void>
    private let closer: AsyncStream<Void>.Continuation

    init(host: String, user: String) {
        self.host = host
        self.user = user
        (closed, closer) = AsyncStream.makeStream(of: Void.self)
    }

    func startShell(size: TerminalSize, command: String?) async throws -> any TerminalShell {
        DemoShell(prompt: DemoScreen.prompt(user: user, host: host))
    }

    func openSubsystem(_ name: String) async throws -> any ByteStreamChannel { throw SSHError.channelRefused }
    func checkAlive(timeout: Duration) async -> Bool { true }
    func close() async { closer.finish() }

    func waitUntilClosed() async -> SSHError? {
        for await _ in closed {}
        return nil
    }
}

/// Prints a sample session, and then echoes the input.
nonisolated final class DemoShell: TerminalShell {
    private struct State {
        var line = ""
        var exit: SSHShell.Exit = .unknown
    }

    private let prompt: String
    private let output: AsyncStream<[UInt8]>
    private let printer: AsyncStream<[UInt8]>.Continuation
    private let state = Mutex(State())

    init(prompt: String) {
        self.prompt = prompt
        (output, printer) = AsyncStream.makeStream(of: [UInt8].self)
        show(DemoScreen.start(prompt: prompt))
    }

    func read() async throws -> [UInt8]? {
        for await bytes in output { return bytes }
        return nil
    }

    func write(_ bytes: [UInt8]) async throws {
        for scalar in String(decoding: bytes, as: UTF8.self).unicodeScalars { type(scalar) }
    }

    func resize(_ size: TerminalSize) async {}
    func waitForExit() async -> SSHShell.Exit { state.withLock { $0.exit } }
    func close() async { printer.finish() }

    private func type(_ scalar: Unicode.Scalar) {
        switch scalar {
        case "\r", "\n":
            let command = state.withLock { state in
                defer { state.line = "" }
                return state.line.trimmingCharacters(in: .whitespaces)
            }
            show("\r\n")
            run(command)
        case "\u{03}":
            state.withLock { $0.line = "" }
            show("^C\r\n" + prompt)
        case "\u{7f}":
            if state.withLock({ $0.line.popLast() }) != nil { show("\u{08} \u{08}") }
        case " "..."~":
            state.withLock { $0.line.unicodeScalars.append(scalar) }
            show(String(scalar))
        default:
            break
        }
    }

    private func run(_ command: String) {
        switch command {
        case "": show(prompt)
        case "ls": show(DemoScreen.files + prompt)
        case "git status": show(DemoScreen.gitStatus + prompt)
        case "htop": show(DemoScreen.processes + prompt)
        case "clear": show("\u{1b}[2J\u{1b}[H" + prompt)
        case "exit":
            state.withLock { $0.exit = .code(0) }
            show("logout\r\n")
            printer.finish()
        default:
            let name = command.split(separator: " ").first.map(String.init) ?? command
            show("zsh: command not found: \(name)\r\n" + prompt)
        }
    }

    private func show(_ text: String) {
        printer.yield(Array(text.utf8))
    }
}
#endif

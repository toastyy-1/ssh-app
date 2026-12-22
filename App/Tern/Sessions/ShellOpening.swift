import TernCore
import TernSSH

/// The parts of `TernSSH` that a session needs. The app uses the real connection. Unit tests and the demo mode for
/// screenshots use a fake one.
nonisolated protocol ConnectionOpening: Sendable {
    func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> any TerminalConnection
}

nonisolated protocol TerminalConnection: Sendable {
    var security: SSHSecurityInfo { get }
    func startShell(size: TerminalSize, command: String?) async throws -> any TerminalShell
    func openSubsystem(_ name: String) async throws -> any ByteStreamChannel
    func checkAlive(timeout: Duration) async -> Bool
    func waitUntilClosed() async -> SSHError?
    func close() async
}

nonisolated protocol TerminalShell: ByteStreamChannel {
    func resize(_ size: TerminalSize) async
    func waitForExit() async -> SSHShell.Exit
}

nonisolated extension SSHShell: TerminalShell {}

nonisolated extension SSHConnection: TerminalConnection {
    func startShell(size: TerminalSize, command: String?) async throws -> any TerminalShell {
        try await openShell(size: size, command: command)
    }
}

nonisolated struct SSHOpener: ConnectionOpening {
    func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> any TerminalConnection {
        try await SSHConnection.connect(options, delegate: delegate)
    }
}

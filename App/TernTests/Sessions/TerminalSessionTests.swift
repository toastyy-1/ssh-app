import Foundation
import TernCore
import TernSSH
import Testing

@testable import Tern

@MainActor
struct TerminalSessionTests {
    private let scheduler = ReconnectScheduler()

    private func session(_ host: Host = .sample(), _ opener: any ConnectionOpening) -> TerminalSession {
        let pool = ConnectionPool(
            opener: opener, makeDelegate: { _, _ in SilentDelegate() }, attemptDidEnd: { _ in })
        return TerminalSession(
            host: host,
            terminal: TerminalController(preferences: Preferences()),
            services: TerminalSession.Services(
                pool: pool, scheduler: scheduler, waitUntilUnlocked: {}, currentVersion: { $0 }, didConnect: { _ in }))
    }

    @Test func exitKeepsTheSession() async {
        let connection = FakeConnection()
        let session = session(.sample(), FakeOpener([.success(connection)]))
        session.start()
        await eventually("Connected") { session.state == .connected }
        #expect(session.security != nil)
        connection.shell.finish(.code(3))
        await eventually("Ended") { session.state == .ended(.exited(3)) }
        await eventually("The connection closes") { connection.isClosed }
    }

    @Test func startCommandGoesOnceAfterTheFirstOutput() async {
        let connection = FakeConnection()
        let session = session(.sample(command: "cd /srv"), FakeOpener([.success(connection)]))
        session.start()
        await eventually("Connected") { session.state == .connected }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(connection.shell.input.isEmpty)
        connection.shell.show("$ ")
        await eventually("Command") { connection.shell.input == "cd /srv\n" }
        connection.shell.show("$ ")
        try? await Task.sleep(for: .milliseconds(30))
        #expect(connection.shell.input == "cd /srv\n")
        #expect(connection.commands == [nil])
    }

    @Test func tmuxReplacesTheStartCommand() async {
        let connection = FakeConnection()
        let session = session(.sample(tmux: "main", command: "cd /srv"), FakeOpener([.success(connection)]))
        session.start()
        connection.shell.show("$ ")
        await eventually("Connected") { session.state == .connected }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(connection.commands == [ShellText.tmuxCommand(session: "main")])
        #expect(connection.shell.input.isEmpty)
    }

    @Test func aBadTmuxNameNeverReachesTheServer() async {
        let opener = FakeOpener([])
        let session = session(.sample(tmux: "a; rm -rf /"), opener)
        session.start()
        await eventually("Ended") { session.state == .ended(.invalidTmuxName) }
        #expect(opener.count == 0)
    }

    @Test func reconnectsAfterALostConnection() async {
        let (first, second) = (FakeConnection(), FakeConnection())
        let opener = FakeOpener([.success(first), .failure(.networkUnreachable), .success(second)])
        let session = session(.sample(command: "deploy"), opener)
        session.start()
        first.shell.show("$ ")
        await eventually("Command") { first.shell.input == "deploy\n" }
        first.lose()
        await eventually("Reconnecting") { session.state == .reconnecting(attempt: 1) }
        // Text for the old shell must not go to the new one.
        session.send("lost")
        scheduler.enteredForeground()
        await eventually("Second attempt") { session.state == .reconnecting(attempt: 2) }
        scheduler.enteredForeground()
        await eventually("Connected") { session.state == .connected }
        second.shell.show("$ ")
        try? await Task.sleep(for: .milliseconds(30))
        #expect(second.shell.input.isEmpty)
    }

    @Test func theFirstConnectionDoesNotRetry() async {
        let opener = FakeOpener([.failure(.timedOut)])
        let session = session(.sample(), opener)
        session.start()
        await eventually("Ended") { session.state == .ended(.failed(.timedOut)) }
        #expect(opener.count == 1)
    }

    @Test func aRefusedSignInStopsTheReconnect() async {
        let connection = FakeConnection()
        let opener = FakeOpener([.success(connection), .failure(.authenticationFailed(available: [.password]))])
        let session = session(.sample(), opener)
        session.start()
        await eventually("Connected") { session.state == .connected }
        connection.lose()
        await eventually("Reconnecting") { session.state == .reconnecting(attempt: 1) }
        scheduler.enteredForeground()
        await eventually("Ended") {
            session.state == .ended(.failed(.authenticationFailed(available: [.password])))
        }
        #expect(opener.count == 2)
    }

    @Test func closeStopsAnAttempt() async {
        let session = session(.sample(), StuckOpener())
        session.start()
        try? await Task.sleep(for: .milliseconds(20))
        session.close()
        #expect(session.state == .ended(.closed))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(session.state == .ended(.closed))
    }

    @Test func theUserCanReconnect() async {
        let opener = FakeOpener([.failure(.timedOut), .success(FakeConnection())])
        let session = session(.sample(), opener)
        session.start()
        await eventually("Ended") { session.hasEnded }
        session.reconnect()
        await eventually("Connected") { session.state == .connected }
    }

    @Test func cleansTheTitle() async {
        let connection = FakeConnection()
        let session = session(.sample(), FakeOpener([.success(connection)]))
        session.start()
        // A right-to-left override can turn the text around.
        connection.shell.show("\u{1b}]0;root\u{202e}moc.elpmaxe\u{07}")
        await eventually("Title") { session.title == "rootmoc.elpmaxe" }
        connection.shell.show("\u{1b}]0;" + String(repeating: "a", count: 500) + "\u{07}")
        await eventually("Short title") { session.title.count == 81 }
    }

    @Test func typedTextKeepsItsOrder() async {
        let connection = FakeConnection()
        let session = session(.sample(), FakeOpener([.success(connection)]))
        session.start()
        await eventually("Connected") { session.state == .connected }
        let text = "the quick brown fox jumps over the lazy dog"
        for character in text { session.terminal.type(String(character)) }
        await eventually("All keys") { connection.shell.input == text }
    }
}

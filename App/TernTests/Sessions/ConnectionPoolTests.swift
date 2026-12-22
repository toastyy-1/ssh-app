import Foundation
import TernCore
import TernSSH
import Testing

@testable import Tern

@MainActor
struct ConnectionPoolTests {
    private func pool(_ opener: any ConnectionOpening, ended: @escaping (UUID) -> Void = { _ in }) -> ConnectionPool {
        ConnectionPool(opener: opener, makeDelegate: { _, _ in SilentDelegate() }, attemptDidEnd: ended)
    }

    @Test func usersShareOneConnectionUntilTheLastOneLeaves() async throws {
        let connection = FakeConnection()
        let opener = FakeOpener([.success(connection)])
        let pool = pool(opener)
        let host = Host.sample()
        let (first, second) = (UUID(), UUID())

        async let one = pool.acquire(host, user: first)
        async let two = pool.acquire(host, user: second)
        #expect(try await one === two)
        #expect(opener.count == 1)
        #expect(pool.openKeys == [ConnectionPool.Key(host)])

        pool.release(user: first)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(!connection.isClosed)
        pool.release(user: second)
        #expect(pool.openKeys.isEmpty)
        await eventually("The connection closes") { connection.isClosed }
    }

    @Test func anEditedAddressGetsANewConnection() async throws {
        let opener = FakeOpener([.success(FakeConnection()), .success(FakeConnection())])
        let pool = pool(opener)
        var host = Host.sample()
        let first = try await pool.acquire(host, user: UUID())
        host.endpoint.port = 2222
        let second = try await pool.acquire(host, user: UUID())
        #expect(first !== second)
        #expect(opener.count == 2)
    }

    @Test func releaseStopsAnAttemptAndItsQuestions() async {
        var ended: [UUID] = []
        let pool = pool(StuckOpener()) { ended.append($0) }
        let user = UUID()
        let task = Task { try await pool.acquire(.sample(), user: user) }
        try? await Task.sleep(for: .milliseconds(20))
        pool.release(user: user)
        await #expect(throws: ConnectionPool.Failure(error: .cancelled, reason: nil)) { try await task.value }
        #expect(!ended.isEmpty)
    }

    @Test func aFailedAttemptIsNotReused() async throws {
        let pool = pool(FakeOpener([.failure(.timedOut), .success(FakeConnection())]))
        let host = Host.sample()
        await #expect(throws: ConnectionPool.Failure(error: .timedOut, reason: nil)) {
            try await pool.acquire(host, user: UUID())
        }
        _ = try await pool.acquire(host, user: UUID())
    }

    @Test func aDeadConnectionIsLost() async throws {
        let connection = FakeConnection()
        let pool = pool(FakeOpener([.success(connection)]))
        let link = try await pool.acquire(.sample(), user: UUID())
        pool.checkOpenConnections()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(!link.isLost)
        connection.setAlive(false)
        pool.checkOpenConnections()
        await eventually("The connection is lost") { link.isLost && connection.isClosed }
        #expect(pool.openKeys.isEmpty)
    }

    @Test func aTrackedChannelReportsItsEndOnce() async throws {
        let shell = FakeShell()
        let count = Counter()
        do {
            let channel = TrackedChannel(shell) { count.increment() }
            shell.show("x")
            #expect(try await channel.read() == Array("x".utf8))
            #expect(count.value == 0)
            await channel.close()
            #expect(try await channel.read() == nil)
        }
        #expect(count.value == 1)
        // A client that nobody closed must not keep the connection open.
        _ = TrackedChannel(shell) { count.increment() }
        #expect(count.value == 2)
    }
}

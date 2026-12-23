import Crypto
import Foundation
import NIOCore
import NIOPosix
import TernCore
import Testing

@testable import NIOSSH
@testable import TernSSH

private let size = TerminalSize(columns: 80, rows: 24)

@Suite(.enabled(if: SSHD.isAvailable, "There is no sshd on this computer."), .timeLimit(.minutes(2)))
struct ConnectionLifeTests {
    @Test func serverDies() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "echo ready; sleep 60")
            _ = try await shell.read(until: "ready")
            let start = ContinuousClock.now
            try server.signalSessions(SIGKILL)
            #expect(await connection.waitUntilClosed() == .connectionLost)
            #expect(ContinuousClock.now - start < .seconds(5))
            #expect(await sshError { try await shell.readAll() } == .connectionLost)
            #expect(await sshError { try await shell.write([1]) } == .connectionLost)
            #expect(await shell.waitForExit() == .unknown)
            #expect(await connection.checkAlive(timeout: .seconds(1)) == false)
        }
    }

    @Test func readerAndWaitersEndWhenTheAppCloses() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            let shell = try await connection.openShell(size: size, command: "sleep 60")
            async let read = shell.read()
            async let exit = shell.waitForExit()
            async let end = connection.waitUntilClosed()
            try await Task.sleep(for: .milliseconds(200))
            await connection.close()
            #expect(try await read == nil)
            #expect(await exit == .unknown)
            #expect(await end == nil)
        }
    }

    @Test func forgottenConnectionCloses() async throws {
        try await withServer { server in
            let handler: NIOLoopBound<WeakReference>
            do {
                let connection = try await server.connect()
                handler = try await connection.loop.submit { [bound = connection.handler, loop = connection.loop] in
                    NIOLoopBound(WeakReference(bound.value), eventLoop: loop)
                }.get()
                #expect(try !server.sessionProcesses().isEmpty)
            }
            try await expectEventually { try server.sessionProcesses().isEmpty }
            // There is no reference cycle.
            try await expectEventually {
                try await handler.eventLoop.submit { handler.value.object == nil }.get()
            }
        }
    }

    private final class WeakReference {
        weak var object: ConnectionHandler?
        init(_ object: ConnectionHandler) { self.object = object }
    }

    @Test func shellKeepsItsConnection() async throws {
        try await withServer { server in
            let shell = try await server.connect().openShell(size: size, command: nil)
            try await Task.sleep(for: .milliseconds(200))
            try await shell.write(Array("echo still \"alive\"\n".utf8))
            _ = try await shell.read(until: "still alive")
        }
    }

    @Test func keepAliveFindsADeadServer() async throws {
        try await withServer { server in
            let connection = try await server.connect {
                $0.keepAliveInterval = .milliseconds(300)
                $0.keepAliveMaximumMisses = 3
            }
            // An idle server that answers is not dead.
            try await Task.sleep(for: .seconds(2))
            _ = try await connection.run("true", outputLimit: 0, timeout: .seconds(10))

            try server.signalSessions(SIGSTOP)
            let start = ContinuousClock.now
            #expect(await connection.waitUntilClosed() == .connectionLost)
            #expect(ContinuousClock.now - start < .seconds(5))
        }
    }

    @Test func checkAlive() async throws {
        try await withServer { server in
            let connection = try await server.connect()
            #expect(await connection.checkAlive(timeout: .seconds(10)))

            // The answer waits behind the output that the shell sends without end.
            let shell = try await connection.openShell(size: size, command: "yes")
            #expect(await connection.checkAlive(timeout: .seconds(10)))
            await shell.close()
            // After this round trip, no output of `yes` is on its way any more.
            _ = try await connection.run("true", outputLimit: 0, timeout: .seconds(30))

            try server.signalSessions(SIGSTOP)
            let start = ContinuousClock.now
            #expect(await connection.checkAlive(timeout: .milliseconds(500)) == false)
            #expect(ContinuousClock.now - start < .seconds(3))
            #expect(await connection.waitUntilClosed() == .connectionLost)
        }
    }

    /// The server also checks us. We must answer, or it closes the connection.
    @Test func keepAliveOfTheServer() async throws {
        try await withServer(["ClientAliveInterval 1", "ClientAliveCountMax 1"]) { server in
            let connection = try await server.connect { $0.keepAliveInterval = .seconds(60) }
            try await Task.sleep(for: .seconds(4))
            let shell = try await connection.openShell(size: size, command: "echo ready; sleep 4; echo done")
            _ = try await shell.read(until: "done")
            await connection.close()
        }
    }

    // MARK: Questions

    @Test func timeForTheUserDoesNotCount() async throws {
        try await withServer { server in
            let slow = TestDelegate(
                trust: { _ in
                    try? await Task.sleep(for: .seconds(2))
                    return true
                },
                credential: { _ in
                    try? await Task.sleep(for: .seconds(2))
                    return .key(TestKeys.ed25519.key)
                })
            let connection = try await server.connect(slow) { $0.connectTimeout = .seconds(1) }
            await connection.close()
        }
    }

    enum OpenQuestion: CaseIterable { case trust, credential }

    /// A delegate that waits at a gate for this question.
    private func delegate(waitingAt gate: Gate, for question: OpenQuestion) -> TestDelegate {
        TestDelegate(
            trust: { _ in
                if question == .trust { await gate.pass() }
                return true
            },
            credential: { _ in
                if question == .credential { await gate.pass() }
                return .key(TestKeys.ed25519.key)
            })
    }

    @Test(arguments: OpenQuestion.allCases)
    func cancelDuringAQuestion(_ question: OpenQuestion) async throws {
        try await withServer { server in
            let gate = Gate()
            let task = Task { try await server.connect(delegate(waitingAt: gate, for: question)) }
            await expectEventually { gate.arrivals == 1 }
            task.cancel()
            // This must not wait for the delegate.
            #expect(await sshError { try await task.value } == .cancelled)
            try await expectEventually { try server.sessionProcesses().isEmpty }
            // A late answer does nothing.
            gate.open()
        }
    }

    @Test(arguments: OpenQuestion.allCases)
    func serverDiesDuringAQuestion(_ question: OpenQuestion) async throws {
        try await withServer { server in
            let gate = Gate()
            let task = Task { try await server.connect(delegate(waitingAt: gate, for: question)) }
            await expectEventually { gate.arrivals == 1 }
            try server.signalSessions(SIGKILL)
            #expect(await sshError { try await task.value } == .closedByServer)
            gate.open()
        }
    }

    /// NIOSSH holds a promise for each question. It must complete when the connection ends, also without an answer.
    @Test func openPromisesCompleteAtTheEnd() async throws {
        let loop = MultiThreadedEventLoopGroup.singleton.next()
        let gate = Gate()
        let delegate = TestDelegate(
            trust: { _ in
                await gate.pass()
                return true
            },
            answer: { _ in
                await gate.pass()
                return ["late"]
            })
        func handler() -> NIOLoopBoundBox<ConnectionHandler> {
            NIOLoopBoundBox.makeBoxSendingValue(
                ConnectionHandler(
                    options: SSHOptions(endpoint: Endpoint(host: "example.com"), username: "user"),
                    delegate: delegate, loop: loop, result: Pending()), eventLoop: loop)
        }
        let first = handler()
        let trust = loop.flatSubmit {
            let promise = loop.makePromise(of: Void.self)
            first.value.negotiated = NIOSSHNegotiatedAlgorithms(
                keyExchange: "curve25519-sha256", hostKey: "ssh-ed25519", cipher: "aes256-gcm@openssh.com")
            first.value.validateHostKey(
                hostKey: NIOSSHPrivateKey(ed25519Key: .init()).publicKey, validationCompletePromise: promise)
            first.value.finish(.connectionLost)
            return promise.futureResult
        }
        #expect(await sshError { try await trust.get() } == .connectionLost)

        let second = handler()
        let answers = loop.flatSubmit {
            let promise = loop.makePromise(of: [String].self)
            let challenge = NIOSSHKeyboardInteractiveChallenge(
                .init(name: "", instruction: "", prompts: [.init(text: "Code:", echo: false)]))
            second.value.respondToKeyboardInteractiveChallenge(challenge, responsePromise: promise)
            second.value.finish(nil)
            return promise.futureResult
        }
        #expect(await sshError { try await answers.get() } == .cancelled)
        gate.open()
    }

    @Test func theTaskOfAQuestionIsCancelled() async throws {
        try await withServer { server in
            let wasCancelled = Gate()
            let started = Gate()
            started.open()
            let delegate = TestDelegate(trust: { _ in
                await started.pass()
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { wasCancelled.open() }
                return true
            })
            let task = Task { try await server.connect(delegate) }
            await expectEventually { started.arrivals == 1 }
            task.cancel()
            _ = await task.result
            await wasCancelled.pass()
        }
    }

    @Test func cancelAtRandomTimes() async throws {
        try await withServer { server in
            for delay in 0..<40 {
                let task = Task { try await server.connect() }
                try await Task.sleep(for: .milliseconds(delay))
                task.cancel()
                let error = await sshError { try await task.value }
                #expect(error == nil || error == .cancelled)
            }
            try await expectEventually { try server.sessionProcesses().isEmpty }
        }
    }
}

@Suite(.serialized, .enabled(if: SSHD.hasPAM, "Needs root on Linux and an sshd with PAM."), .timeLimit(.minutes(2)))
struct ChallengeLifeTests {
    @Test(arguments: [false, true])
    func endDuringAChallenge(_ serverDies: Bool) async throws {
        try await withTemporaryUser { name, _ in
            try await withServer(["UsePAM yes", "KbdInteractiveAuthentication yes"]) { server in
                let gate = Gate()
                let delegate = TestDelegate(credentials: [.keyboardInteractive]) { _ in
                    await gate.pass()
                    return ["late"]
                }
                let task = Task { try await server.connect(user: name, delegate) }
                await expectEventually { gate.arrivals == 1 }
                if serverDies { try server.signalSessions(SIGKILL) } else { task.cancel() }
                #expect(await sshError { try await task.value } == (serverDies ? .closedByServer : .cancelled))
                gate.open()
            }
        }
    }
}

/// These tests need no sshd.
@Suite(.timeLimit(.minutes(2)))
struct UnreachableServerTests {
    private func connect(host: String = "127.0.0.1", port: Int, timeout: Duration = .seconds(10)) async -> SSHError? {
        var options = SSHOptions(endpoint: Endpoint(host: host, port: port), username: "user")
        options.connectTimeout = timeout
        return await sshError { try await SSHConnection.connect(options, delegate: TestDelegate()) }
    }

    /// A server that accepts the TCP connection and then does what `initializer` wants.
    private func withListener(
        _ initializer: @escaping @Sendable (any Channel) -> EventLoopFuture<Void> = {
            $0.eventLoop.makeSucceededVoidFuture()
        },
        _ body: (Int) async throws -> Void
    ) async throws {
        let listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer(initializer).bind(host: "127.0.0.1", port: 0).get()
        do {
            try await body(try #require(listener.localAddress?.port))
        } catch {
            try await listener.close()
            throw error
        }
        try await listener.close()
    }

    @Test func refused() async throws {
        // A socket that has the port but does not listen. On Linux it stays open, so no other test can take the port. On
        // macOS it must close first: Apple's kernel drops a request to such a socket and does not refuse it.
        #if canImport(Darwin)
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let descriptor = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        #if !canImport(Darwin)
        defer { close(descriptor) }
        #endif
        let address = try SocketAddress(ipAddress: "127.0.0.1", port: 0)
        let port = address.withSockAddr { pointer, size -> Int in
            #expect(bind(descriptor, pointer, socklen_t(size)) == 0)
            var bound = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let result = withUnsafeMutablePointer(to: &bound) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
            }
            #expect(result == 0)
            return Int(UInt16(bigEndian: bound.sin_port))
        }
        #if canImport(Darwin)
        close(descriptor)
        #endif
        #expect(await connect(port: port) == .connectionRefused)
    }

    @Test func nameThatDoesNotExist() async {
        #expect(await connect(host: "tern-test.invalid", port: 22, timeout: .seconds(30)) == .cannotResolveHost)
    }

    @Test func serverThatNeverAnswers() async throws {
        try await withListener { port in
            let start = ContinuousClock.now
            #expect(await connect(port: port, timeout: .milliseconds(500)) == .timedOut)
            #expect(ContinuousClock.now - start < .seconds(3))
        }
    }

    @Test func cancelWhileTheServerIsSilent() async throws {
        try await withListener { port in
            let task = Task { await connect(port: port, timeout: .seconds(60)) }
            try await Task.sleep(for: .milliseconds(200))
            task.cancel()
            #expect(await task.value == .cancelled)
        }
    }

    @Test func cancelBeforeTheStart() async throws {
        try await withListener { port in
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await connect(port: port)
            }
            #expect(await task.value == .cancelled)
        }
    }

    @Test func serverThatClosesAtOnce() async throws {
        try await withListener({ $0.close() }) { port in
            #expect(await connect(port: port) == .closedByServer)
        }
    }

    @Test func otherProtocol() async throws {
        final class Talker: ChannelInboundHandler {
            typealias InboundIn = ByteBuffer
            func channelActive(context: ChannelHandlerContext) {
                let text = String(repeating: "HTTP/1.1 400 Bad Request\r\n", count: 2000)
                context.writeAndFlush(NIOAny(ByteBuffer(string: text)), promise: nil)
            }
        }
        let http: @Sendable (any Channel) -> EventLoopFuture<Void> = { channel in
            channel.eventLoop.makeCompletedFuture { try channel.pipeline.syncOperations.addHandler(Talker()) }
        }
        try await withListener(http) { port in
            let error = await connect(port: port)
            guard case .protocolError = error else {
                Issue.record("\(String(describing: error))")
                return
            }
        }
    }

    /// The server must not open channels, for example for port forwarding.
    @Test func serverThatOpensAChannel() async throws {
        let (channels, continuation) = AsyncStream.makeStream(of: (any Channel).self)
        try await withListener({ channel in
            continuation.yield(channel)
            return FakeServer.install(on: channel)
        }) { port in
            let options = SSHOptions(endpoint: Endpoint(host: "127.0.0.1", port: port), username: "user")
            let connection = try await SSHConnection.connect(options, delegate: TestDelegate())
            let server = try #require(await channels.first { _ in true })
            let opened = server.eventLoop.flatSubmit {
                let promise = server.eventLoop.makePromise(of: (any Channel).self)
                do {
                    try server.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                        .createChannel(promise, channelType: .session, nil)
                } catch {
                    promise.fail(error)
                }
                return promise.futureResult
            }
            await #expect(throws: NIOSSHError.self) { _ = try await opened.get() }
            // The connection continues.
            #expect(await connection.checkAlive(timeout: .seconds(10)))
            await connection.close()
        }
    }

    /// OpenSSH does not send the error output of a subsystem, but other servers do.
    @Test func errorOutputDoesNotGetIntoASubsystem() async throws {
        try await withListener({ FakeServer.install(on: $0) }) { port in
            let options = SSHOptions(endpoint: Endpoint(host: "127.0.0.1", port: port), username: "user")
            let connection = try await SSHConnection.connect(options, delegate: TestDelegate())
            let noisy = try await connection.openSubsystem("noisy")
            #expect(String(decoding: try await noisy.readAll(), as: UTF8.self) == "data")
            await connection.close()
        }
    }
}

/// A server for behaviour that OpenSSH does not have. It accepts every user.
private enum FakeServer {
    static func install(on channel: any Channel) -> EventLoopFuture<Void> {
        channel.eventLoop.makeCompletedFuture {
            let server = NIOSSHHandler(
                role: .server(.init(hostKeys: [.init(ed25519Key: .init())], userAuthDelegate: AcceptEveryone())),
                allocator: channel.allocator
            ) { channel, _ in
                channel.eventLoop.makeCompletedFuture { try channel.pipeline.syncOperations.addHandler(Noise()) }
            }
            try channel.pipeline.syncOperations.addHandler(server)
        }
    }

    private final class AcceptEveryone: NIOSSHServerUserAuthenticationDelegate {
        let supportedAuthenticationMethods = NIOSSHAvailableUserAuthenticationMethods.publicKey
        func requestReceived(
            request: NIOSSHUserAuthenticationRequest, responsePromise: EventLoopPromise<NIOSSHUserAuthenticationOutcome>
        ) {
            responsePromise.succeed(.success)
        }
    }

    /// Answers the first request with some output on both streams, and closes the channel.
    private final class Noise: ChannelInboundHandler {
        typealias InboundIn = SSHChannelData
        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
            for (type, text) in [(SSHChannelData.DataType.stdErr, "error"), (.channel, "data")] {
                let data = SSHChannelData(type: type, data: .byteBuffer(ByteBuffer(string: text)))
                context.writeAndFlush(NIOAny(data), promise: nil)
            }
            context.close(promise: nil)
        }
    }
}

struct ErrorMappingTests {
    @Test func systemErrors() {
        func map(_ code: CInt, isConnected: Bool) -> SSHError {
            SSHError(IOError(errnoCode: code, reason: "test"), isConnected: isConnected)
        }
        #expect(map(ECONNREFUSED, isConnected: false) == .connectionRefused)
        #expect(map(EHOSTUNREACH, isConnected: false) == .networkUnreachable)
        #expect(map(ENETUNREACH, isConnected: false) == .networkUnreachable)
        #expect(map(ETIMEDOUT, isConnected: false) == .timedOut)
        #expect(map(ECONNRESET, isConnected: false) == .closedByServer)
        for code in [ECONNRESET, ETIMEDOUT, EPIPE, ENETDOWN, ENOTCONN] {
            #expect(map(code, isConnected: true) == .connectionLost)
        }
    }

    /// NIOSSH puts complete messages in its descriptions, and one of them holds the password.
    @Test func descriptionsOfNIOSSHDoNotGetOut() {
        let error = NIOSSHError.protocolViolation(protocolName: "user auth", violation: "secret")
        #expect(SSHError(error, isConnected: false) == .protocolError("protocolViolation"))
    }
}

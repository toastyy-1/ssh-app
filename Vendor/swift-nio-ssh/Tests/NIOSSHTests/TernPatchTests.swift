//===----------------------------------------------------------------------===//
//
// TERN PATCH: this file is not part of upstream swift-nio-ssh.
// It tests the changes in Vendor/swift-nio-ssh/TERN-PATCHES.md.
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import Crypto
import NIOConcurrencyHelpers
import NIOCore
import NIOEmbedded
import XCTest

@testable import NIOSSH

// MARK: Keyboard-interactive messages

final class TernKeyboardInteractiveMessageTests: XCTestCase {
    private let request = SSHMessage.UserAuthInfoRequestMessage(
        name: "Login",
        instruction: "Two steps",
        prompts: [.init(text: "Password: ", echo: false), .init(text: "Code: ", echo: true)]
    )

    func testInfoRequestRoundTrip() throws {
        var buffer = ByteBuffer()
        buffer.writeSSHMessage(.userAuthInfoRequest(self.request))
        XCTAssertEqual(buffer.getInteger(at: 0, as: UInt8.self), 60)
        XCTAssertEqual(try buffer.readSSHMessage(isClient: true), .userAuthInfoRequest(self.request))
        XCTAssertEqual(buffer.readableBytes, 0)
    }

    func testInfoRequestWithoutPrompts() throws {
        let empty = SSHMessage.UserAuthInfoRequestMessage(name: "", instruction: "", prompts: [])
        var buffer = ByteBuffer()
        buffer.writeSSHMessage(.userAuthInfoRequest(empty))
        XCTAssertEqual(try buffer.readSSHMessage(isClient: true), .userAuthInfoRequest(empty))
    }

    func testInfoResponseHasTheFormatOfTheRFC() {
        var buffer = ByteBuffer()
        buffer.writeSSHMessage(.userAuthInfoResponse(.init(responses: ["ab", ""])))
        XCTAssertEqual(
            Array(buffer.readableBytesView),
            [61, 0, 0, 0, 2, 0, 0, 0, 2, UInt8(ascii: "a"), UInt8(ascii: "b"), 0, 0, 0, 0]
        )
    }

    func testEveryTruncatedInfoRequestIsIncomplete() throws {
        var complete = ByteBuffer()
        complete.writeSSHMessage(.userAuthInfoRequest(self.request))
        for length in 0..<complete.readableBytes {
            var truncated = try XCTUnwrap(complete.getSlice(at: 0, length: length))
            XCTAssertNil(try truncated.readSSHMessage(isClient: true), "length \(length)")
        }
    }

    func testTooManyPromptsAreRefusedBeforeTheyAreRead() {
        for count in [UInt32(SSHMessage.UserAuthInfoRequestMessage.maximumPrompts + 1), .max] {
            var buffer = ByteBuffer()
            buffer.writeInteger(SSHMessage.UserAuthInfoRequestMessage.id)
            for _ in 0..<3 { buffer.writeSSHString("".utf8) }
            buffer.writeInteger(count)
            XCTAssertThrowsError(try buffer.readSSHMessage(isClient: true)) { error in
                XCTAssertEqual((error as? NIOSSHError)?.type, .invalidSSHMessage)
            }
        }
    }

    func testMessage60MeansPublicKeyOKForAServer() throws {
        let key = NIOSSHPrivateKey(ed25519Key: .init()).publicKey
        var buffer = ByteBuffer()
        buffer.writeSSHMessage(.userAuthPKOK(.init(key: key)))
        XCTAssertEqual(try buffer.readSSHMessage(isClient: false), .userAuthPKOK(.init(key: key)))
    }
}

// MARK: Keyboard-interactive state machine

private final class QuestionDelegate: NIOSSHClientUserAuthenticationDelegate {
    var offer: NIOSSHUserAuthenticationOffer.Offer = .keyboardInteractive
    var answers: [String]? = ["one", "two"]
    private(set) var challenges: [NIOSSHKeyboardInteractiveChallenge] = []

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        nextChallengePromise.succeed(.init(username: "user", serviceName: "", offer: self.offer))
    }

    func respondToKeyboardInteractiveChallenge(
        _ challenge: NIOSSHKeyboardInteractiveChallenge,
        responsePromise: EventLoopPromise<[String]>
    ) {
        self.challenges.append(challenge)
        if let answers = self.answers {
            responsePromise.succeed(answers)
        } else {
            responsePromise.fail(ChannelError.eof)
        }
    }
}

final class TernKeyboardInteractiveStateTests: XCTestCase {
    private let loop = EmbeddedEventLoop()
    private let delegate = QuestionDelegate()
    private let challenge = SSHMessage.UserAuthInfoRequestMessage(
        name: "",
        instruction: "",
        prompts: [.init(text: "1", echo: false), .init(text: "2", echo: true)]
    )

    private func makeStateMachine() -> UserAuthenticationStateMachine {
        UserAuthenticationStateMachine(
            role: .client(.init(userAuthDelegate: self.delegate, serverAuthDelegate: AcceptAllHostKeysDelegate())),
            loop: self.loop,
            sessionID: ByteBuffer(repeating: 1, count: 32)
        )
    }

    /// Brings the machine to the point at which the offer of the delegate is on its way to the server.
    private func sendOffer(_ machine: inout UserAuthenticationStateMachine) throws {
        machine.sendServiceRequest(try XCTUnwrap(machine.beginAuthentication()))
        let offer = try machine.receiveServiceAccept(.init(service: "ssh-userauth"))
        machine.sendUserAuthRequest(try XCTUnwrap(try offer?.wait()))
    }

    private func assertRefused(_ machine: inout UserAuthenticationStateMachine, line: UInt = #line) {
        XCTAssertThrowsError(try machine.receiveUserAuthInfoRequest(self.challenge), line: line) { error in
            XCTAssertEqual((error as? NIOSSHError)?.type, .protocolViolation, line: line)
        }
    }

    func testSeveralRoundsThenSuccess() throws {
        var machine = self.makeStateMachine()
        try self.sendOffer(&machine)
        for _ in 0..<3 {
            let answers = try machine.receiveUserAuthInfoRequest(self.challenge).wait()
            XCTAssertEqual(answers.responses, ["one", "two"])
            try machine.sendUserAuthInfoResponse(answers)
        }
        XCTAssertNoThrow(try machine.receiveUserAuthSuccess())
        XCTAssertEqual(self.delegate.challenges.count, 3)
        XCTAssertEqual(self.delegate.challenges.first?.prompts.map(\.echo), [false, true])
    }

    func testChallengeBeforeAuthenticationIsRefused() throws {
        var machine = self.makeStateMachine()
        self.assertRefused(&machine)
        machine.sendServiceRequest(try XCTUnwrap(machine.beginAuthentication()))
        self.assertRefused(&machine)
        XCTAssertTrue(self.delegate.challenges.isEmpty)
    }

    func testChallengeForAnotherMethodIsRefused() throws {
        for offer in [NIOSSHUserAuthenticationOffer.Offer.none, .password(.init(password: "secret"))] {
            self.delegate.offer = offer
            var machine = self.makeStateMachine()
            try self.sendOffer(&machine)
            self.assertRefused(&machine)
        }
        XCTAssertTrue(self.delegate.challenges.isEmpty)
    }

    func testSecondChallengeBeforeTheAnswerIsRefused() throws {
        var machine = self.makeStateMachine()
        try self.sendOffer(&machine)
        _ = try machine.receiveUserAuthInfoRequest(self.challenge)
        self.assertRefused(&machine)
    }

    func testChallengeAfterSuccessIsRefused() throws {
        var machine = self.makeStateMachine()
        try self.sendOffer(&machine)
        try machine.receiveUserAuthSuccess()
        self.assertRefused(&machine)
    }

    func testWrongNumberOfAnswersIsNotSent() throws {
        for answers in [[], ["one"], ["one", "two", "three"]] {
            var machine = self.makeStateMachine()
            try self.sendOffer(&machine)
            _ = try machine.receiveUserAuthInfoRequest(self.challenge)
            XCTAssertThrowsError(try machine.sendUserAuthInfoResponse(.init(responses: answers)))
        }
    }

    func testDelegateCanStop() throws {
        self.delegate.answers = nil
        var machine = self.makeStateMachine()
        try self.sendOffer(&machine)
        let answers = try machine.receiveUserAuthInfoRequest(self.challenge)
        XCTAssertThrowsError(try answers.wait())
    }
}

// MARK: Hybrid key exchange

final class TernHybridKeyExchangeTests: XCTestCase {
    private let allocator = ByteBufferAllocator()
    private let hostKey = NIOSSHPrivateKey(ed25519Key: .init())
    private let sizes = AES256GCMOpenSSHTransportProtection.keySizes

    private func makeClient(session: ByteBuffer? = nil) -> MLKEM768X25519KeyExchange {
        .init(
            ourRole: .client(
                .init(userAuthDelegate: QuestionDelegate(), serverAuthDelegate: AcceptAllHostKeysDelegate())
            ),
            previousSessionIdentifier: session
        )
    }

    private func serverReply(
        to message: SSHMessage.KeyExchangeECDHInitMessage,
        session: ByteBuffer? = nil
    ) throws -> (KeyExchangeResult, SSHMessage.KeyExchangeECDHReplyMessage) {
        var server = MLKEM768X25519KeyExchange(
            ourRole: .server(.init(hostKeys: [self.hostKey], userAuthDelegate: DenyThenAcceptDelegate(messagesToDeny: 0))),
            previousSessionIdentifier: session
        )
        var bytes = ByteBuffer(string: "exchange")
        return try server.completeKeyExchangeServerSide(
            clientKeyExchangeMessage: message,
            serverHostKey: self.hostKey,
            initialExchangeBytes: &bytes,
            allocator: self.allocator,
            expectedKeySizes: self.sizes
        )
    }

    private func finish(
        _ client: inout MLKEM768X25519KeyExchange,
        _ reply: SSHMessage.KeyExchangeECDHReplyMessage
    ) throws -> KeyExchangeResult {
        var bytes = ByteBuffer(string: "exchange")
        return try client.receiveServerKeyExchangePayload(
            serverKeyExchangeMessage: reply,
            initialExchangeBytes: &bytes,
            allocator: self.allocator,
            expectedKeySizes: self.sizes
        )
    }

    func testBothSidesAgree() throws {
        for session in [nil, ByteBuffer(repeating: 7, count: 32)] {
            var client = self.makeClient(session: session)
            let message = client.initiateKeyExchangeClientSide(allocator: self.allocator)
            XCTAssertEqual(message.publicKey.readableBytes, 1184 + 32)
            let (server, reply) = try self.serverReply(to: message, session: session)
            XCTAssertEqual(reply.publicKey.readableBytes, 1088 + 32)
            let result = try self.finish(&client, reply)
            XCTAssertEqual(result.sessionID, server.sessionID)
            XCTAssertEqual(result.keys.initialInboundIV, server.keys.initialOutboundIV)
            XCTAssertEqual(result.keys.initialOutboundIV, server.keys.initialInboundIV)
            XCTAssertEqual(result.keys.inboundEncryptionKey, server.keys.outboundEncryptionKey)
            XCTAssertEqual(result.keys.outboundEncryptionKey, server.keys.inboundEncryptionKey)
            XCTAssertNotEqual(result.keys.inboundEncryptionKey, result.keys.outboundEncryptionKey)
            if let session { XCTAssertEqual(result.sessionID, session) }
        }
    }

    func testReplyWithTheWrongLengthIsRefused() throws {
        var client = self.makeClient()
        let message = client.initiateKeyExchangeClientSide(allocator: self.allocator)
        let (_, reply) = try self.serverReply(to: message)
        for length in [0, 1, 32, 1088, 1088 + 31, 1088 + 33, 1088 + 64] {
            var bytes = Array(reply.publicKey.readableBytesView.prefix(length))
            bytes += Array(repeating: 0, count: length - bytes.count)
            var changed = reply
            changed.publicKey = ByteBuffer(bytes: bytes)
            XCTAssertThrowsError(try self.finish(&client, changed), "length \(length)") { error in
                XCTAssertEqual((error as? NIOSSHError)?.type, .protocolViolation)
            }
        }
    }

    func testAllZeroClassicalKeyIsRefused() throws {
        var client = self.makeClient()
        let message = client.initiateKeyExchangeClientSide(allocator: self.allocator)
        var (_, reply) = try self.serverReply(to: message)
        reply.publicKey.setRepeatingByte(0, count: 32, at: reply.publicKey.writerIndex - 32)
        XCTAssertThrowsError(try self.finish(&client, reply)) { error in
            // The key agreement must fail, not the signature check after it.
            XCTAssertNotEqual((error as? NIOSSHError)?.type, .invalidExchangeHashSignature)
        }
    }

    func testChangedCiphertextFailsTheSignatureCheck() throws {
        var client = self.makeClient()
        let message = client.initiateKeyExchangeClientSide(allocator: self.allocator)
        var (_, reply) = try self.serverReply(to: message)
        let index = reply.publicKey.readerIndex + 100
        let byte = try XCTUnwrap(reply.publicKey.getInteger(at: index, as: UInt8.self))
        reply.publicKey.setInteger(byte ^ 1, at: index)
        XCTAssertThrowsError(try self.finish(&client, reply)) { error in
            XCTAssertEqual((error as? NIOSSHError)?.type, .invalidExchangeHashSignature)
        }
    }

    func testServerRefusesAClientMessageWithTheWrongLength() {
        for length in [0, 32, 1184, 1184 + 31, 1184 + 33] {
            XCTAssertThrowsError(
                try self.serverReply(to: .init(publicKey: ByteBuffer(repeating: 0, count: length))),
                "length \(length)"
            )
        }
    }
}

// MARK: Handler

private final class ReadRecorder: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    private(set) var bytes: [UInt8] = []
    private(set) var readCount = 0

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .byteBuffer(let buffer) = self.unwrapInboundIn(data).data {
            self.bytes += Array(buffer.readableBytesView)
        }
        self.readCount += 1
    }
}

final class TernHandlerPatchTests: XCTestCase {
    private var channel = BackToBackEmbeddedChannel()

    override func setUp() {
        self.channel = BackToBackEmbeddedChannel()
    }

    override func tearDown() {
        try? self.channel.finish()
    }

    private func connect(_ harness: TestHarness = TestHarness()) throws {
        try self.channel.configureWithHarness(harness)
        try self.channel.activate()
        try self.channel.interactInMemory()
    }

    /// Opens a channel and returns the client side, the server side and a recorder on the server side.
    private func openChannel() throws -> (client: Channel, server: Channel, recorder: ReadRecorder) {
        let client = try self.channel.createNewChannel()
        try self.channel.interactInMemory()
        let server = try XCTUnwrap(self.channel.activeServerChannels.first)
        let recorder = ReadRecorder()
        try server.pipeline.syncOperations.addHandler(recorder)
        return (client, server, recorder)
    }

    /// Closes the client and drops the bytes that it did not deliver.
    private func closeClient() throws {
        self.channel.client.close(promise: nil)
        self.channel.run()
        while try self.channel.client.readOutbound(as: IOData.self) != nil {}
    }

    func testHybridExchangeIsPreferredAndReported() throws {
        let reported = NIOLockedValueBox<[NIOSSHNegotiatedAlgorithms]>([])
        var configuration = SSHClientConfiguration(
            userAuthDelegate: InfinitePasswordDelegate(),
            serverAuthDelegate: AcceptAllHostKeysDelegate()
        )
        configuration.negotiatedAlgorithmsHandler = { algorithms in reported.withLockedValue { $0.append(algorithms) } }
        let server = NIOSSHHandler(
            role: .server(
                .init(
                    hostKeys: [.init(ed25519Key: .init())],
                    userAuthDelegate: DenyThenAcceptDelegate(messagesToDeny: 0)
                )
            ),
            allocator: self.channel.server.allocator,
            inboundChildChannelInitializer: nil
        )
        let client = NIOSSHHandler(
            role: .client(configuration),
            allocator: self.channel.client.allocator,
            inboundChildChannelInitializer: nil
        )
        try self.channel.client.pipeline.syncOperations.addHandler(client)
        try self.channel.server.pipeline.syncOperations.addHandler(server)
        try self.channel.activate()
        try self.channel.interactInMemory()

        let expected = NIOSSHNegotiatedAlgorithms(
            keyExchange: "mlkem768x25519-sha256",
            hostKey: "ssh-ed25519",
            cipher: "aes256-gcm@openssh.com"
        )
        XCTAssertEqual(reported.withLockedValue { $0 }, [expected])

        // The report comes again after a new key exchange, and the connection still works.
        try server._rekey()
        try self.channel.interactInMemory()
        XCTAssertEqual(reported.withLockedValue { $0 }, [expected, expected])
        let alive = self.channel.client.eventLoop.makePromise(of: Void.self)
        client.sendKeepAlive(promise: alive)
        try self.channel.interactInMemory()
        XCTAssertNoThrow(try alive.futureResult.wait())
    }

    func testKeepAliveIsAnsweredByAPeerThatDoesNotKnowIt() throws {
        try self.connect()
        let promise = self.channel.client.eventLoop.makePromise(of: Void.self)
        self.channel.clientSSHHandler?.sendKeepAlive(promise: promise)
        try self.channel.interactInMemory()
        XCTAssertNoThrow(try promise.futureResult.wait())
    }

    func testKeepAliveFailsWhenTheConnectionCloses() throws {
        try self.connect()
        let promise = self.channel.client.eventLoop.makePromise(of: Void.self)
        self.channel.clientSSHHandler?.sendKeepAlive(promise: promise)
        try self.closeClient()
        XCTAssertThrowsError(try promise.futureResult.wait())
    }

    func testMessagesDuringAKeyExchangeArriveAfterIt() throws {
        try self.connect()
        let (client, _, recorder) = try self.openChannel()

        // The server starts a new key exchange. The client has read the first message and waits for the next one.
        try XCTUnwrap(self.channel.serverSSHHandler)._rekey()
        try self.channel.client.writeInbound(XCTUnwrap(self.channel.server.readOutbound(as: IOData.self)))

        let writes = ["a", "b", "c"].map { text in
            client.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(string: text))))
        }
        let request = client.triggerUserOutboundEvent(SSHChannelRequestEvent.SignalRequest(signal: "INT"))
        let alive = self.channel.client.eventLoop.makePromise(of: Void.self)
        self.channel.clientSSHHandler?.sendKeepAlive(promise: alive)
        XCTAssertEqual(recorder.bytes, [])

        try self.channel.interactInMemory()
        XCTAssertEqual(recorder.bytes, Array("abc".utf8))
        for write in writes { XCTAssertNoThrow(try write.wait()) }
        XCTAssertNoThrow(try request.wait())
        XCTAssertNoThrow(try alive.futureResult.wait())
    }

    func testMessagesDuringAKeyExchangeFailWhenTheConnectionCloses() throws {
        try self.connect()
        let (client, _, _) = try self.openChannel()
        try XCTUnwrap(self.channel.serverSSHHandler)._rekey()
        try self.channel.client.writeInbound(XCTUnwrap(self.channel.server.readOutbound(as: IOData.self)))
        let write = client.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(string: "a"))))
        try self.closeClient()
        XCTAssertThrowsError(try write.wait())
    }

    func testEmptyDataMessagesAreDropped() throws {
        try self.connect()
        let (client, _, recorder) = try self.openChannel()
        for _ in 0..<100 {
            client.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer())), promise: nil)
        }
        try self.channel.interactInMemory()
        XCTAssertEqual(recorder.readCount, 0)
    }

    func testDisconnectMessageGivesAnEventBeforeTheChannelCloses() throws {
        try self.connect()
        let events = UserEventExpecter()
        try self.channel.client.pipeline.syncOperations.addHandler(events)
        try XCTUnwrap(self.channel.serverSSHHandler)._disconnect()
        try self.channel.interactInMemory()
        XCTAssertEqual(events.userEvents.filter { $0 is NIOSSHDisconnectEvent }.count, 1)
        XCTAssertFalse(self.channel.client.isActive)
    }
}

final class TernChildChannelPatchTests: XCTestCase {
    /// A maximum packet size of zero made the library split a write into empty packets for ever.
    func testPeerWithMaximumPacketSizeZeroIsRefused() throws {
        final class Sink: SSHMultiplexerDelegate {
            let channel: Channel?
            var messages: [SSHMessage] = []
            init(channel: Channel) { self.channel = channel }
            func writeFromChildChannel(_ message: SSHMessage, _ promise: EventLoopPromise<Void>?) {
                self.messages.append(message)
                promise?.succeed(())
            }
            func flushFromChildChannel() {}
        }
        let parent = EmbeddedChannel()
        try parent.connect(to: .init(unixDomainSocketPath: "/fake")).wait()
        let sink = Sink(channel: parent)
        let multiplexer = SSHChannelMultiplexer(
            delegate: sink,
            allocator: parent.allocator,
            childChannelInitializer: nil,
            maximumPacketSize: 1 << 17
        )
        let promise = parent.eventLoop.makePromise(of: Channel.self)
        multiplexer.createChildChannel(promise, channelType: .session) { channel, _ in
            channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(string: "a"))), promise: nil)
            return channel.eventLoop.makeSucceededFuture(())
        }
        parent.embeddedEventLoop.run()
        try multiplexer.receiveMessage(
            .channelOpenConfirmation(
                .init(recipientChannel: 0, senderChannel: 0, initialWindowSize: 1000, maximumPacketSize: 0)
            )
        )
        XCTAssertThrowsError(try promise.futureResult.wait())
        parent.embeddedEventLoop.run()
        multiplexer.parentHandlerRemoved()
        _ = try? parent.finish()
    }
}

/// The end of data can come from either side first.
final class TernChannelEOFTests: XCTestCase {
    private func activeChannel() throws -> ChildChannelStateMachine {
        var machine = ChildChannelStateMachine(localChannelID: 1)
        machine.sendChannelOpen(
            .init(type: .session, senderChannel: 1, initialWindowSize: 1024, maximumPacketSize: 1024))
        try machine.receiveChannelOpenConfirmation(
            .init(recipientChannel: 1, senderChannel: 2, initialWindowSize: 1024, maximumPacketSize: 1024))
        return machine
    }

    func testOurEOFIsPermittedAfterTheEOFOfThePeer() throws {
        var machine = try self.activeChannel()
        try machine.receiveChannelEOF(.init(recipientChannel: 1))
        XCTAssertNoThrow(try machine.sendChannelEOF(.init(recipientChannel: 2)))
        // The exit status comes after both EOF messages.
        XCTAssertNoThrow(
            try machine.receiveChannelRequest(.init(recipientChannel: 1, type: .exitStatus(0), wantReply: false)))
        XCTAssertNoThrow(try machine.receiveChannelClose(.init(recipientChannel: 1)))
    }

    func testOurEOFIsPermittedOnlyOnce() throws {
        var machine = try self.activeChannel()
        XCTAssertNoThrow(try machine.sendChannelEOF(.init(recipientChannel: 2)))
        XCTAssertThrowsError(try machine.sendChannelEOF(.init(recipientChannel: 2)))
    }
}

/// A key that signs outside the library.
final class TernExternalKeyTests: XCTestCase {
    private final class Delegate: NIOSSHClientUserAuthenticationDelegate {
        let offer: NIOSSHUserAuthenticationOffer.Offer
        init(_ offer: NIOSSHUserAuthenticationOffer.Offer) { self.offer = offer }

        func nextAuthenticationType(
            availableMethods: NIOSSHAvailableUserAuthenticationMethods,
            nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
        ) {
            nextChallengePromise.succeed(.init(username: "ana", serviceName: "", offer: self.offer))
        }
    }

    /// Holds a signature request until the test answers it.
    private final class Signer: @unchecked Sendable {
        var payload: [UInt8] = []
        var promise: EventLoopPromise<[UInt8]>?
    }

    private func start(
        _ key: NIOSSHPublicKey,
        _ signer: Signer,
        loop: EmbeddedEventLoop
    ) throws -> EventLoopFuture<SSHMessage.UserAuthRequestMessage?> {
        let delegate = Delegate(
            .externalKey(
                .init(publicKey: key) { payload, promise in
                    signer.payload = payload
                    signer.promise = promise
                }
            )
        )
        var machine = UserAuthenticationStateMachine(
            role: .client(.init(userAuthDelegate: delegate, serverAuthDelegate: AcceptAllHostKeysDelegate())),
            loop: loop,
            sessionID: ByteBuffer(repeating: 7, count: 32)
        )
        machine.sendServiceRequest(try XCTUnwrap(machine.beginAuthentication()))
        return try XCTUnwrap(try machine.receiveServiceAccept(.init(service: "ssh-userauth")))
    }

    func testTheRequestWaitsForEachKindOfSignature() throws {
        let ed25519 = Curve25519.Signing.PrivateKey()
        let p256 = P256.Signing.PrivateKey()
        let p384 = P384.Signing.PrivateKey()
        let p521 = P521.Signing.PrivateKey()
        let cases: [(NIOSSHPrivateKey, ([UInt8]) throws -> Data)] = [
            (.init(ed25519Key: ed25519), { try ed25519.signature(for: $0) }),
            (.init(p256Key: p256), { try p256.signature(for: $0).rawRepresentation }),
            (.init(p384Key: p384), { try p384.signature(for: $0).rawRepresentation }),
            (.init(p521Key: p521), { try p521.signature(for: $0).rawRepresentation }),
        ]
        for (key, sign) in cases {
            let loop = EmbeddedEventLoop()
            let signer = Signer()
            var message: SSHMessage.UserAuthRequestMessage?
            try self.start(key.publicKey, signer, loop: loop).whenSuccess { message = $0 }
            loop.run()
            XCTAssertNil(message)
            try XCTUnwrap(signer.promise).succeed(Array(sign(signer.payload)))
            loop.run()
            guard case .publicKey(.known(let sent, .some)) = message?.method else {
                XCTFail("There is no signed request")
                continue
            }
            XCTAssertEqual(sent, key.publicKey)
            XCTAssertEqual(message?.username, "ana")
            XCTAssertEqual(message?.service, "ssh-connection")
        }
    }

    func testAWrongSignatureIsNotSent() throws {
        let key = Curve25519.Signing.PrivateKey()
        let other = Curve25519.Signing.PrivateKey()
        for answer in [Array(try other.signature(for: Array("x".utf8))), [], [1, 2, 3]] {
            let loop = EmbeddedEventLoop()
            let signer = Signer()
            let request = try self.start(NIOSSHPrivateKey(ed25519Key: key).publicKey, signer, loop: loop)
            try XCTUnwrap(signer.promise).succeed(answer)
            XCTAssertThrowsError(try request.wait()) {
                XCTAssertEqual(($0 as? NIOSSHError)?.type, .invalidUserAuthSignature)
            }
        }
    }

    func testTheSignerCanFail() throws {
        struct Refusal: Error {}
        let loop = EmbeddedEventLoop()
        let signer = Signer()
        let request = try self.start(
            NIOSSHPrivateKey(p256Key: .init()).publicKey, signer, loop: loop)
        try XCTUnwrap(signer.promise).fail(Refusal())
        XCTAssertThrowsError(try request.wait()) { XCTAssertTrue($0 is Refusal) }
    }
}

import Crypto
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import Synchronization
import TernCore
import TernKeys

/// The state of one connection, from the TCP connection to the end.
///
/// All code here runs on the event loop of the connection, so it needs no locks. ``finish(_:)`` is the only way to the
/// end. It completes every open promise and every waiting task, so nothing can wait for ever.
final class ConnectionHandler: ChannelInboundHandler {
    typealias InboundIn = Never

    /// How long the server may take for each step of the sign-in. Some servers wait for a confirmation on another
    /// device, so this is as long as the usual login limit of OpenSSH.
    private static let signInStepLimit = TimeAmount.seconds(120)
    /// A server can send any number of banners. More than this is not useful to a person.
    private static let maximumBannerCount = 20

    /// A question that the delegate did not answer yet.
    private struct Question {
        let id: Int
        let task: Task<Void, Never>
        /// Completes the NIOSSH promise that waits for the answer.
        let abandon: (SSHError) -> Void
    }

    private let options: SSHOptions
    private let delegate: any SSHConnectionDelegate
    private let loop: any EventLoop
    private let result: Pending<SSHConnection>

    private var channel: (any Channel)?
    private var ssh: NIOSSHHandler?
    private let activity = ActivityHandler()

    private var question: Question?
    private var questionCount = 0
    private var bannerTask: Task<Void, Never>?
    private var bannerCount = 0

    var negotiated: NIOSSHNegotiatedAlgorithms?
    private var trustedKey: PresentedHostKey?
    private var security: SharedSecurityInfo?
    private var hasAskedForMethods = false
    private var available: Set<SSHAuthMethod> = []
    private var rejected = 0
    /// The credential that the server must answer now.
    private var openCredential: SSHAuthMethod?
    private var isConnected = false

    /// The time that remains for the current network phase. It stands still while a question is open.
    private var timeLeft: TimeAmount
    private var deadline: (task: Scheduled<Void>, end: NIODeadline)?

    private var keepAliveTask: Scheduled<Void>?
    private var bytesAtLastKeepAlive = 0
    private var silentIntervals = 0

    private(set) var end: End?
    private var endWaiters: [Pending<SSHError?>] = []

    /// How the connection ended. `reason` is nil if the app closed it.
    struct End {
        let reason: SSHError?
    }

    init(
        options: SSHOptions, delegate: any SSHConnectionDelegate, loop: any EventLoop,
        result: Pending<SSHConnection>
    ) {
        self.options = options
        self.delegate = delegate
        self.loop = loop
        self.result = result
        self.timeLeft = TimeAmount(options.connectTimeout)
    }

    // MARK: Start

    func start() {
        guard end == nil else { return }
        startDeadline()
        ClientBootstrap(group: loop)
            .connectTimeout(timeLeft)
            // The handlers go into the pipeline after the connection is open. Until then nothing may read, or the
            // first bytes of the server could get lost.
            .channelOption(.autoRead, value: false)
            .channelOption(.tcpOption(.tcp_nodelay), value: 1)
            // Together with `BackPressureHandler`: if the server does not read our answers, we stop reading its
            // requests. The high mark is larger than the window of a channel, so normal uploads do not reach it.
            .channelOption(.writeBufferWaterMark, value: .init(low: 1 << 20, high: 8 << 20))
            .connect(host: options.endpoint.host, port: options.endpoint.port)
            .assumeIsolated()
            .whenComplete { result in
                switch result {
                case .success(let channel): self.didOpen(channel)
                case .failure(let error): self.finish(SSHError(error, isConnected: false))
                }
            }
    }

    private func didOpen(_ channel: any Channel) {
        guard end == nil else {
            channel.close(promise: nil)
            return
        }
        self.channel = channel
        channel.closeFuture.assumeIsolated().whenComplete { _ in
            // If nothing gave a better reason before, the TCP connection ended without a message.
            self.finish(self.isConnected ? .connectionLost : .closedByServer)
        }

        let bound = NIOLoopBound(self, eventLoop: loop)
        var configuration = SSHClientConfiguration(userAuthDelegate: self, serverAuthDelegate: self)
        configuration.negotiatedAlgorithmsHandler = { bound.value.negotiated = $0 }
        // The window of a channel is 64 times this value: 2 MiB, the same as the OpenSSH client.
        configuration.maximumPacketSize = 32 * 1024
        let ssh = NIOSSHHandler(
            role: .client(configuration), allocator: channel.allocator,
            // Tern has no port forwarding and no agent forwarding, so the server has no reason to open a channel.
            inboundChildChannelInitializer: { channel, _ in
                channel.eventLoop.makeFailedFuture(SSHError.channelRefused)
            }
        )
        self.ssh = ssh
        do {
            try channel.pipeline.syncOperations.addHandlers([BackPressureHandler(), activity, ssh, self])
        } catch {
            finish(SSHError(error, isConnected: false))
            return
        }
        channel.setOption(.autoRead, value: true).assumeIsolated().whenFailure { _ in self.finish(.closedByServer) }
    }

    // MARK: End

    /// Ends the connection. Only the first call has an effect. `reason` is nil if the app closed the connection.
    func finish(_ reason: SSHError?) {
        guard end == nil else { return }
        end = End(reason: reason)
        stopDeadline()
        keepAliveTask?.cancel()
        bannerTask?.cancel()
        channel?.close(promise: nil)
        if let question {
            self.question = nil
            question.task.cancel()
            question.abandon(reason ?? .cancelled)
        }
        result.complete(.failure(reason ?? .cancelled))
        for waiter in endWaiters { waiter.complete(.success(reason)) }
        endWaiters = []
    }

    /// Why an operation on this connection failed.
    var endReason: SSHError {
        guard let end else { return .connectionLost }
        return end.reason ?? .cancelled
    }

    var hasEnded: Bool { end != nil }

    func whenEnded(_ waiter: Pending<SSHError?>) {
        if let end { waiter.complete(.success(end.reason)) } else { endWaiters.append(waiter) }
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        // NIOSSHHandler holds its delegates, and this object is the delegate. Break the cycle.
        ssh = nil
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        let isFromNetworkLayer = error is NIOSSHError || error is IOError || error is SSHError || error is ChannelError
        if openCredential == .publicKey, !isFromNetworkLayer {
            // NIOSSH asks the key for a signature when it writes the request. The Secure Enclave can refuse this.
            finish(.protocolError("The key could not create a signature."))
        } else {
            finish(SSHError(error, isConnected: isConnected))
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is UserAuthSuccessEvent:
            didConnect()
        case let banner as NIOUserAuthBannerEvent:
            showBanner(banner.message)
        case is NIOSSHDisconnectEvent:
            // OpenSSH disconnects after too many wrong credentials and does not send a normal refusal for the last.
            let refusesCredential = openCredential != nil && question == nil
            finish(refusesCredential ? .authenticationFailed(available: available) : .closedByServer)
        default:
            break
        }
    }

    // MARK: Time limit

    private func startDeadline() {
        let task = loop.assumeIsolated().scheduleTask(in: timeLeft) { self.finish(.timedOut) }
        deadline = (task, .now() + timeLeft)
    }

    private func stopDeadline() {
        guard let deadline else { return }
        deadline.task.cancel()
        timeLeft = max(deadline.end - .now(), .zero)
        self.deadline = nil
    }

    private func restartDeadline(_ limit: TimeAmount) {
        stopDeadline()
        timeLeft = limit
        startDeadline()
    }

    // MARK: Questions to the delegate

    /// Runs a question outside the event loop and brings the answer back.
    private func ask<Answer: Sendable>(
        _ body: @escaping @Sendable (any SSHConnectionDelegate) async -> Answer,
        abandon: @escaping (SSHError) -> Void,
        then: @escaping (Answer) -> Void
    ) {
        if let end {
            abandon(end.reason ?? .cancelled)
            return
        }
        stopDeadline()
        questionCount += 1
        let id = questionCount
        let receive = NIOLoopBound(
            { (answer: Answer) in
                // If the connection ended in the meantime, `finish` completed the promise already.
                guard self.question?.id == id else { return }
                self.question = nil
                self.startDeadline()
                then(answer)
            }, eventLoop: loop)
        let task = Task { [delegate, loop, bannerTask] in
            // The user must see the message of the server before the question that belongs to it.
            await bannerTask?.value
            let answer = await body(delegate)
            loop.execute { receive.value(answer) }
        }
        question = Question(id: id, task: task, abandon: abandon)
    }

    private func showBanner(_ message: String) {
        let text = UntrustedText.multiline(message)
        guard end == nil, !text.isEmpty, bannerCount < Self.maximumBannerCount else { return }
        bannerCount += 1
        bannerTask = Task { [delegate, bannerTask] in
            await bannerTask?.value
            await delegate.didReceiveBanner(text)
        }
    }

    // MARK: Connected

    private func didConnect() {
        guard end == nil, let security else { return }
        isConnected = true
        openCredential = nil
        stopDeadline()
        scheduleKeepAlive()
        // If the waiting task is cancelled at this moment, nobody keeps this object, and its `deinit` closes the
        // connection.
        result.complete(
            .success(SSHConnection(handler: NIOLoopBound(self, eventLoop: loop), loop: loop, security: security)))
    }

    /// Opens a channel for a shell, a command or a subsystem.
    func openSession(_ session: SessionHandler) {
        guard end == nil, let ssh else {
            session.openFailed(endReason)
            return
        }
        let promise = loop.makePromise(of: (any Channel).self)
        ssh.createChannel(promise, channelType: .session) { channel, _ in
            channel.eventLoop.makeCompletedFuture {
                // Without automatic reads, NIOSSH gives window space back to the server only when the app reads.
                try channel.syncOptions?.setOption(.autoRead, value: false)
                // With this option, EOF arrives in order after the data, and does not close the channel.
                try channel.syncOptions?.setOption(.allowRemoteHalfClosure, value: true)
                try channel.pipeline.syncOperations.addHandler(session)
            }
        }
        promise.futureResult.assumeIsolated().whenFailure { error in
            session.openFailed(self.end == nil ? SSHError(error, isConnected: true) : self.endReason)
        }
    }

    // MARK: Keepalive

    private func scheduleKeepAlive() {
        let interval = TimeAmount(options.keepAliveInterval)
        guard interval > .zero else { return }
        keepAliveTask = loop.assumeIsolated().scheduleTask(in: interval) { self.keepAlive() }
    }

    private func keepAlive() {
        silentIntervals = activity.byteCount == bytesAtLastKeepAlive ? silentIntervals + 1 : 0
        bytesAtLastKeepAlive = activity.byteCount
        if silentIntervals >= max(options.keepAliveMaximumMisses, 1) {
            finish(.connectionLost)
            return
        }
        // Only the arrival of data counts, so the answer itself is not interesting.
        ssh?.sendKeepAlive(promise: loop.makePromise())
        scheduleKeepAlive()
    }

    /// Sends one keepalive. If there is no sign of life in time, it ends the connection.
    func checkAlive(timeout: Duration, answer: Pending<Bool>) {
        guard end == nil, let ssh else {
            answer.complete(.success(false))
            return
        }
        let limit = TimeAmount(timeout)
        let secondHalf = NIODeadline.now() + .nanoseconds(limit.nanoseconds / 2)
        let deadline = loop.assumeIsolated().scheduleTask(in: limit) {
            // On a slow network the answer can wait behind a lot of other data. Fresh data also proves that the
            // connection is alive. Data from the first half does not count, because it can be old data that waited in
            // the socket while iOS had stopped the app.
            let hasFreshData = self.activity.lastArrival > secondHalf
            answer.complete(.success(hasFreshData))
            if !hasFreshData { self.finish(.connectionLost) }
        }
        let promise = loop.makePromise(of: Void.self)
        promise.futureResult.assumeIsolated().whenComplete { result in
            deadline.cancel()
            if case .success = result { answer.complete(.success(true)) } else { answer.complete(.success(false)) }
        }
        ssh.sendKeepAlive(promise: promise)
    }

    /// The number of bytes that arrived from the network. For tests of the flow control.
    var receivedByteCount: Int { activity.byteCount }
}

// MARK: - Host key

extension ConnectionHandler: NIOSSHClientServerAuthenticationDelegate {
    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise promise: EventLoopPromise<Void>) {
        // This runs inside the state machine of NIOSSH. Do not call `finish` here. A failed promise comes back through
        // `errorCaught`.
        guard let key = PresentedHostKey(hostKey), let negotiated else {
            promise.fail(SSHError.protocolError("The host key is not readable."))
            return
        }
        let info = SSHSecurityInfo(keyExchange: negotiated.keyExchange, cipher: negotiated.cipher, hostKey: key)
        if let trustedKey {
            // A new key exchange. The user trusted exactly one key for this connection.
            guard key == trustedKey else {
                promise.fail(SSHError.hostKeyRejected)
                return
            }
            security?.value = info
            promise.succeed(())
            return
        }
        ask({ await $0.trusts(key) }, abandon: { promise.fail($0) }) { isTrusted in
            guard isTrusted else {
                promise.fail(SSHError.hostKeyRejected)
                return
            }
            self.trustedKey = key
            self.security = SharedSecurityInfo(info)
            promise.succeed(())
        }
    }
}

extension PresentedHostKey {
    init?(_ key: NIOSSHPublicKey) {
        let line = String(openSSHPublicKey: key)
        let parts = line.split(separator: " ")
        guard parts.count == 2, let blob = Data(base64Encoded: String(parts[1])) else { return nil }
        let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
        self.init(
            algorithm: String(parts[0]), publicKey: line,
            fingerprint: "SHA256:" + digest.prefix { $0 != "=" })
    }
}

// MARK: - Sign-in

extension ConnectionHandler: NIOSSHClientUserAuthenticationDelegate {
    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise promise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        // NIOSSH calls this only after the host key check. This guard keeps passwords safe if that ever changes.
        guard trustedKey != nil else {
            promise.fail(SSHError.hostKeyRejected)
            return
        }
        restartDeadline(Self.signInStepLimit)

        guard hasAskedForMethods else {
            // The server tells its methods only in the answer to a request. `none` is a request without any secret.
            hasAskedForMethods = true
            promise.succeed(offer(.none))
            return
        }
        if openCredential != nil { rejected += 1 }
        openCredential = nil
        available = Set(availableMethods)
        guard !available.isEmpty else {
            promise.fail(SSHError.authenticationFailed(available: []))
            return
        }

        ask(
            { [available, rejected] in await $0.nextCredential(available: available, rejected: rejected) },
            abandon: { promise.fail($0) }
        ) { credential in
            guard let credential else {
                // Without a refusal, the user did not want to sign in. After a refusal, the refusal is the reason.
                let reason = self.rejected > 0 ? SSHError.authenticationFailed(available: self.available) : .cancelled
                promise.fail(reason)
                return
            }
            guard self.available.contains(credential.method) else {
                promise.fail(SSHError.authenticationFailed(available: self.available))
                return
            }
            self.openCredential = credential.method
            switch credential {
            case .key(let key): promise.succeed(self.offer(self.offer(of: key)))
            case .password(let password): promise.succeed(self.offer(.password(.init(password: password))))
            case .keyboardInteractive: promise.succeed(self.offer(.keyboardInteractive))
            }
        }
    }

    private func offer(of key: SigningKey) -> NIOSSHUserAuthenticationOffer.Offer {
        switch key.storage {
        case .local(let key):
            // NIOSSH signs on the event loop. A key in the Secure Enclave needs some milliseconds.
            return .privateKey(.init(privateKey: key))
        case .external(let publicKey, let sign):
            let bound = NIOLoopBound(self, eventLoop: loop)
            return .externalKey(
                .init(publicKey: publicKey) { message, promise in
                    bound.value.askForSignature(of: message, sign: sign, promise: promise)
                })
        }
    }

    /// The user must connect the device and enter a PIN, so this is a question like the others.
    private func askForSignature(
        of message: [UInt8], sign: @escaping @Sendable ([UInt8]) async throws -> [UInt8],
        promise: EventLoopPromise<[UInt8]>
    ) {
        ask(
            { _ -> Result<[UInt8], SSHError> in
                do {
                    return .success(try await sign(message))
                } catch {
                    return .failure(error as? SSHError ?? .protocolError("The key could not create a signature."))
                }
            },
            abandon: { promise.fail($0) }
        ) { promise.completeWith($0.mapError { $0 as any Error }) }
    }

    private func offer(_ offer: NIOSSHUserAuthenticationOffer.Offer) -> NIOSSHUserAuthenticationOffer {
        NIOSSHUserAuthenticationOffer(username: options.username, serviceName: "", offer: offer)
    }

    func respondToKeyboardInteractiveChallenge(
        _ challenge: NIOSSHKeyboardInteractiveChallenge, responsePromise promise: EventLoopPromise<[String]>
    ) {
        restartDeadline(Self.signInStepLimit)
        guard !challenge.prompts.isEmpty else {
            // Servers use a challenge without prompts to show a message, for example "Your password expires soon".
            showBanner(challenge.name + "\n" + challenge.instruction)
            promise.succeed([])
            return
        }
        let cleaned = SSHChallenge(
            name: UntrustedText.singleLine(challenge.name),
            instruction: UntrustedText.multiline(challenge.instruction),
            // Some servers put a complete menu in the prompt, so it keeps its line breaks.
            prompts: challenge.prompts.map { .init(text: UntrustedText.multiline($0.text), isSecret: !$0.echo) }
        )
        ask({ await $0.answers(to: cleaned) }, abandon: { promise.fail($0) }) { answers in
            guard let answers else {
                promise.fail(SSHError.cancelled)
                return
            }
            guard answers.count == cleaned.prompts.count else {
                promise.fail(SSHError.protocolError("The number of answers is wrong."))
                return
            }
            promise.succeed(answers)
        }
    }
}

extension Set<SSHAuthMethod> {
    fileprivate init(_ methods: NIOSSHAvailableUserAuthenticationMethods) {
        self = []
        if methods.contains(.publicKey) { insert(.publicKey) }
        if methods.contains(.password) { insert(.password) }
        if methods.contains(.keyboardInteractive) { insert(.keyboardInteractive) }
    }
}

// MARK: - Helpers

/// The event loop writes this value, and any thread can read it.
final class SharedSecurityInfo: Sendable {
    private let storage: Mutex<SSHSecurityInfo>

    init(_ value: SSHSecurityInfo) {
        storage = Mutex(value)
    }

    var value: SSHSecurityInfo {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

/// Notes when data arrives from the network.
final class ActivityHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private(set) var byteCount = 0
    private(set) var lastArrival = NIODeadline.now()

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        byteCount += unwrapInboundIn(data).readableBytes
        lastArrival = .now()
        context.fireChannelRead(data)
    }
}

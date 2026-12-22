import NIOCore
import NIOSSH
import TernCore

/// Output of a remote program.
struct OutputChunk: Sendable, Equatable {
    var isErrorOutput: Bool
    var bytes: [UInt8]
}

/// One SSH channel: a shell, a command or a subsystem. All code here runs on the event loop of the connection.
///
/// Flow control: the handler asks NIOSSH for data only when a reader waits and the buffer is empty. NIOSSH gives
/// window space back to the server only when it delivers data. So at most two windows (4 MiB) wait in memory, for a
/// server that sends without end.
final class SessionHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData

    /// What to do with the standard error of the program.
    enum ErrorOutput {
        /// Mix it with the standard output, in order of arrival.
        case merge
        case separate
        /// A subsystem speaks a binary protocol on its standard output, and nothing else may get into it.
        case drop
    }

    /// The size of a chunk for the reader. A small size keeps the user interface responsive.
    private static let chunkSize = 64 * 1024

    private let connection: ConnectionHandler
    private let requests: [any Sendable]
    private let errorOutput: ErrorOutput
    private let opened: Pending<NIOLoopBound<SessionHandler>>
    private var context: ChannelHandlerContext?
    /// The number of requests that the server did not answer yet.
    private var openReplies: Int

    /// Full chunks, and then the chunk that still grows.
    private var fullChunks: CircularBuffer<OutputChunk> = []
    private var lastChunk: OutputChunk?
    private(set) var bufferedByteCount = 0
    private var reader: Pending<OutputChunk?>?
    /// Set when no more data can arrive. A nil error means a normal end.
    private var endOfOutput: (error: SSHError?, isLocal: Bool)?

    private var exit: SSHShell.Exit?
    private var exitWaiters: [Pending<SSHShell.Exit>] = []

    /// - Parameters:
    ///   - requests: The `SSHChannelRequestEvent` values that start the program.
    ///   - replies: How many of them ask for a reply.
    init(
        connection: ConnectionHandler, requests: [any Sendable], replies: Int, errorOutput: ErrorOutput,
        opened: Pending<NIOLoopBound<SessionHandler>>
    ) {
        self.connection = connection
        self.requests = requests
        self.openReplies = replies
        self.errorOutput = errorOutput
        self.opened = opened
    }

    // MARK: Open

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
    }

    func channelActive(context: ChannelHandlerContext) {
        // Send everything at once. This saves one round trip for each request.
        for request in requests { context.triggerUserOutboundEvent(request, promise: nil) }
    }

    func openFailed(_ error: SSHError) {
        opened.complete(.failure(error))
    }

    private func didReceiveReply(isSuccess: Bool) {
        guard openReplies > 0 else { return }
        openReplies -= 1
        if !isSuccess {
            openReplies = 0
            openFailed(.channelRefused)
            close()
        } else if openReplies == 0, let context,
            !opened.complete(.success(NIOLoopBound(self, eventLoop: context.eventLoop)))
        {
            // The task that wanted this channel was cancelled.
            close()
        }
    }

    // MARK: Read

    /// Completes the reader when data or the end of the output is there.
    func read(_ reader: Pending<OutputChunk?>) {
        guard self.reader?.isOpen != true else {
            reader.complete(.failure(.protocolError("Two tasks read from one channel.")))
            return
        }
        self.reader = reader
        deliver()
    }

    private func deliver() {
        guard let reader, reader.isOpen else { return }
        if let chunk = fullChunks.first ?? lastChunk {
            // If the reader is cancelled at this moment, the data stays for the next one.
            guard reader.complete(.success(chunk)) else { return }
            bufferedByteCount -= chunk.bytes.count
            if fullChunks.isEmpty { lastChunk = nil } else { fullChunks.removeFirst() }
        } else if let endOfOutput {
            reader.complete(endOfOutput.error.map { .failure($0) } ?? .success(nil))
        } else {
            context?.read()
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let data = unwrapInboundIn(data)
        guard endOfOutput == nil, case .byteBuffer(let buffer) = data.data else { return }
        let isErrorOutput = data.type != .channel
        if isErrorOutput, errorOutput == .drop { return }
        append(buffer, isErrorOutput: isErrorOutput && errorOutput == .separate)
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        deliver()
    }

    /// Copies the data. A slice of the network buffer would keep the complete buffer in memory.
    private func append(_ buffer: ByteBuffer, isErrorOutput: Bool) {
        bufferedByteCount += buffer.readableBytes
        var chunk: OutputChunk
        if let last = lastChunk {
            // Without this, the next line copies all bytes of the chunk again.
            lastChunk = nil
            chunk = last
            if last.isErrorOutput != isErrorOutput || last.bytes.count + buffer.readableBytes > Self.chunkSize {
                fullChunks.append(last)
                chunk = OutputChunk(isErrorOutput: isErrorOutput, bytes: [])
            }
        } else {
            chunk = OutputChunk(isErrorOutput: isErrorOutput, bytes: [])
        }
        chunk.bytes.append(contentsOf: buffer.readableBytesView)
        lastChunk = chunk
    }

    // MARK: Write

    func write(_ bytes: [UInt8], done: Pending<Void>) {
        guard let context, endOfOutput?.isLocal != true else {
            done.complete(.failure(writeError))
            return
        }
        let promise = context.eventLoop.makePromise(of: Void.self)
        promise.futureResult.assumeIsolated().whenComplete { result in
            switch result {
            case .success: done.complete(.success(()))
            case .failure: done.complete(.failure(self.writeError))
            }
        }
        let data = SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: bytes)))
        context.writeAndFlush(wrapOutboundOut(data), promise: promise)
    }

    private var writeError: SSHError {
        if connection.hasEnded { return connection.endReason }
        return endOfOutput?.isLocal == true ? .cancelled : .closedByServer
    }

    /// Tells the program that no more input comes.
    func finishWriting() {
        context?.close(mode: .output, promise: nil)
    }

    func resize(_ size: TerminalSize) {
        let event = SSHChannelRequestEvent.WindowChangeRequest(
            terminalCharacterWidth: size.protocolColumns, terminalRowHeight: size.protocolRows,
            terminalPixelWidth: 0, terminalPixelHeight: 0)
        context?.triggerUserOutboundEvent(event, promise: nil)
    }

    // MARK: End

    func close() {
        guard endOfOutput?.isLocal != true else { return }
        fullChunks = []
        lastChunk = nil
        bufferedByteCount = 0
        endOfOutput = (nil, isLocal: true)
        deliver()
        context?.close(promise: nil)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent: didReceiveReply(isSuccess: true)
        case is ChannelFailureEvent: didReceiveReply(isSuccess: false)
        case let status as SSHChannelRequestEvent.ExitStatus: didExit(.code(status.exitStatus))
        case let signal as SSHChannelRequestEvent.ExitSignal:
            didExit(.signal(UntrustedText.singleLine(signal.signalName, limit: 32)))
        case ChannelEvent.inputClosed: endOutput(nil)
        default: break
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        endOutput(outputError(error))
        context.close(promise: nil)
    }

    /// NIOSSH delivers all remaining data before it calls this.
    func channelInactive(context: ChannelHandlerContext) {
        endOutput(nil)
        openFailed(connection.hasEnded ? connection.endReason : .channelRefused)
        didExit(.unknown)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        // A channel that never opened does not become inactive, but its waiters must end too.
        channelInactive(context: context)
    }

    /// If the connection ended, its reason is better than the error that NIOSSH gives to each channel.
    private func outputError(_ error: any Error) -> SSHError? {
        if connection.hasEnded { return connection.end?.reason }
        return SSHError(error, isConnected: true)
    }

    private func endOutput(_ error: SSHError?) {
        if endOfOutput == nil { endOfOutput = (error, isLocal: false) }
        deliver()
    }

    private func didExit(_ exit: SSHShell.Exit) {
        guard self.exit == nil else { return }
        self.exit = exit
        for waiter in exitWaiters { waiter.complete(.success(exit)) }
        exitWaiters = []
    }

    func whenExited(_ waiter: Pending<SSHShell.Exit>) {
        if let exit { waiter.complete(.success(exit)) } else { exitWaiters.append(waiter) }
    }
}

extension TerminalSize {
    /// SSH sends an unsigned 32-bit number. A layout that is not ready can give zero or less, and some programs crash
    /// with that.
    var protocolColumns: Int { min(max(columns, 1), 10_000) }
    var protocolRows: Int { min(max(rows, 1), 10_000) }
}

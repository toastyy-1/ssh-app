import Foundation
import TernCore

/// Sends requests and gives each reply to the correct caller.
///
/// Requests can overlap. Each has a number, and one task reads all replies.
actor SFTPConnection {
    private enum Waiter {
        case waiting(CheckedContinuation<Reply, any Error>)
        /// Nobody waits for the reply, but it will come, and its number is still in use.
        case abandoned
    }

    private struct Outgoing {
        let id: UInt32
        let isFileData: Bool
        let packet: [UInt8]
    }

    private let channel: any ByteStreamChannel
    private var frames = FrameBuffer()
    private var waiters: [UInt32: Waiter] = [:]
    private var nextID: UInt32 = 0
    private var outbox: [Outgoing] = []
    private var isSending = false
    private var handshake: CheckedContinuation<[UInt8], any Error>?
    private var readerTask: Task<Void, Never>?
    /// Exists as soon as the connection is closed.
    private var closeTask: Task<Void, Never>?
    private var extensions: [String: String] = [:]

    private init(channel: any ByteStreamChannel) {
        self.channel = channel
    }

    static func open(_ channel: any ByteStreamChannel) async throws -> SFTPConnection {
        let connection = SFTPConnection(channel: channel)
        do {
            try await connection.start()
        } catch {
            await connection.close()
            throw error
        }
        return connection
    }

    deinit {
        // A request keeps the connection alive, so here is no waiter. The owner forgot `close()`.
        readerTask?.cancel()
        if closeTask == nil {
            Task { [channel] in await channel.close() }
        }
    }

    func close() async {
        stop(.connectionClosed)
        await closeTask?.value
    }

    func supports(_ name: String) -> Bool {
        extensions[name] == "1"
    }

    // MARK: Start

    private func start() async throws {
        let packet = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                handshake = continuation
                startReader()
                // The first packet has the protocol version in the place of a request number.
                send(PacketWriter(type: .initialize, id: 3), id: 3)
            }
        } onCancel: {
            Task { await self.stop(.cancelled) }
        }
        var reader = PacketReader(packet.dropFirst())
        guard try reader.uint32() == 3 else { throw SFTPError.unsupported }
        while !reader.isAtEnd {
            let name = RemotePath.text(try reader.string())
            extensions[name] = RemotePath.text(try reader.string())
        }
    }

    private func startReader() {
        // The task must not keep the connection alive while it waits for data.
        readerTask = Task { [weak self, channel] in
            do {
                while let bytes = try await channel.read() {
                    guard let self else { return }
                    await self.receive(bytes)
                }
            } catch {
                // The reason is not important here: without a channel, all requests fail in the same way.
            }
            await self?.stop(.connectionClosed)
        }
    }

    // MARK: Requests

    /// Sends a request and waits for its reply. If the task is cancelled, it stops at once with `.cancelled`, and a
    /// late reply is ignored.
    func request(_ type: PacketType, _ content: (inout PacketWriter) -> Void) async throws -> Reply {
        guard closeTask == nil else { throw SFTPError.connectionClosed }
        guard !Task.isCancelled else { throw SFTPError.cancelled }
        let id = newID()
        var writer = PacketWriter(type: type, id: id)
        content(&writer)
        return try await withTaskCancellationHandler {
            // There is no suspension between here and the registration of the waiter. So `cancel`, which must wait for
            // the actor, always finds the waiter.
            try await withCheckedThrowingContinuation { continuation in
                waiters[id] = .waiting(continuation)
                send(writer, id: id, isFileData: type == .write)
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    /// Sends a request and reads the wanted value from the reply. `read` returns nil if the reply has the wrong type.
    func request<Value>(
        _ type: PacketType, _ content: (inout PacketWriter) -> Void, read: (Reply) -> Value?
    ) async throws -> Value {
        let reply = try await request(type, content)
        if let value = read(reply) { return value }
        if case .status(let status) = reply, status.code != Reply.Status.ok { throw status.error }
        let error = SFTPError.protocolError("The server sent a reply of the wrong type.")
        stop(error)
        throw error
    }

    /// Closes a file or folder and does not wait for the result.
    func closeInBackground(_ handle: [UInt8]) {
        guard closeTask == nil else { return }
        let id = newID()
        var writer = PacketWriter(type: .close, id: id)
        writer.append(handle)
        waiters[id] = .abandoned
        send(writer, id: id)
    }

    private func newID() -> UInt32 {
        repeat { nextID &+= 1 } while waiters[nextID] != nil
        return nextID
    }

    private func cancel(_ id: UInt32) {
        guard case .waiting(let continuation) = waiters[id] else { return }
        if let index = outbox.firstIndex(where: { $0.id == id }) {
            // The server never sees this request.
            outbox.remove(at: index)
            waiters[id] = nil
        } else {
            waiters[id] = .abandoned
        }
        continuation.resume(throwing: SFTPError.cancelled)
    }

    // MARK: Output

    private func send(_ writer: PacketWriter, id: UInt32, isFileData: Bool = false) {
        let item = Outgoing(id: id, isFileData: isFileData, packet: writer.finished())
        // An upload can put 1 MB in this queue. Small requests go first, so that the file browser stays fast. This is
        // correct, because nobody closes a file before all replies for its data are here or cancelled.
        if !isFileData, let index = outbox.firstIndex(where: \.isFileData) {
            outbox.insert(item, at: index)
        } else {
            outbox.append(item)
        }
        // One task at a time writes, because parts of two packets must not mix.
        guard !isSending else { return }
        isSending = true
        Task { await sendOutbox() }
    }

    private func sendOutbox() async {
        while !outbox.isEmpty {
            let item = outbox.removeFirst()
            do {
                try await channel.write(item.packet)
            } catch {
                stop(.connectionClosed)
            }
        }
        isSending = false
    }

    // MARK: Input

    private func receive(_ bytes: [UInt8]) {
        guard closeTask == nil else { return }
        frames.append(bytes)
        do throws(SFTPError) {
            while closeTask == nil, let packet = try frames.next() { try receivePacket(packet) }
        } catch {
            stop(error)
        }
    }

    private func receivePacket(_ packet: [UInt8]) throws(SFTPError) {
        if let continuation = handshake {
            guard packet.first == PacketType.version.rawValue else {
                throw .protocolError("The server did not start the file transfer protocol.")
            }
            handshake = nil
            continuation.resume(returning: packet)
            return
        }
        let (id, reply) = try Reply.parse(packet)
        switch waiters.removeValue(forKey: id) {
        case .waiting(let continuation):
            continuation.resume(returning: reply)
        case .abandoned:
            // The open request was cancelled too late. Do not leave the file open on the server.
            if case .handle(let handle) = reply { closeInBackground(handle) }
        case nil:
            throw .protocolError("The server sent a reply that does not belong to a request.")
        }
    }

    // MARK: End

    /// Ends the connection. All requests that wait fail with `reason`, later requests with `.connectionClosed`.
    private func stop(_ reason: SFTPError) {
        guard closeTask == nil else { return }
        closeTask = Task { [channel] in await channel.close() }
        readerTask?.cancel()
        outbox = []
        handshake?.resume(throwing: reason)
        handshake = nil
        let old = waiters
        waiters = [:]
        for case .waiting(let continuation) in old.values {
            continuation.resume(throwing: reason)
        }
    }
}

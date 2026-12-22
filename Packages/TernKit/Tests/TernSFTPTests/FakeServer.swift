import Foundation
import TernCore

@testable import TernSFTP

/// A server in memory whose replies the test controls. It gets complete packets and sends any bytes.
actor FakeServer: ByteStreamChannel {
    struct Request {
        var type: PacketType
        var id: UInt32
        /// The fields after the request number.
        var body: PacketReader
    }

    typealias Handler = @Sendable (Request) throws -> [UInt8]

    private var input: [UInt8] = []
    private var output: [[UInt8]] = []
    private var reader: CheckedContinuation<[UInt8]?, Never>?
    private var writers: [CheckedContinuation<Void, Never>] = []
    private var acceptsData = true
    private let handler: Handler
    private(set) var isClosed = false
    private(set) var requests: [PacketType] = []

    /// The server answers the first packet itself.
    init(_ handler: @escaping Handler) {
        self.init(handler: { request in
            guard request.type == .initialize else { return try handler(request) }
            return packet(.version, 3)
        })
    }

    private init(handler: @escaping Handler) {
        self.handler = handler
    }

    /// The handler gets the first packet too.
    static func withoutStart(_ handler: @escaping Handler) -> FakeServer {
        FakeServer(handler: handler)
    }

    func read() async -> [UInt8]? {
        if !output.isEmpty { return output.removeFirst() }
        if isClosed { return nil }
        return await withCheckedContinuation { reader = $0 }
    }

    func write(_ bytes: [UInt8]) async throws {
        while !acceptsData { await withCheckedContinuation { writers.append($0) } }
        if isClosed { throw SFTPError.connectionClosed }
        input += bytes
        while input.count >= 4 {
            let length = input[..<4].reduce(0) { $0 << 8 | Int($1) }
            guard input.count >= 4 + length else { return }
            let packet = Array(input[4..<4 + length])
            input.removeFirst(4 + length)
            var body = PacketReader(packet.dropFirst())
            let id = try body.uint32()
            guard let type = PacketType(rawValue: packet[0]) else { throw SFTPError.unsupported }
            requests.append(type)
            send(try handler(Request(type: type, id: id, body: body)))
        }
    }

    func close() {
        isClosed = true
        setAcceptsData(true)
        reader?.resume(returning: nil)
        reader = nil
    }

    func send(_ bytes: [UInt8]) {
        guard !bytes.isEmpty, !isClosed else { return }
        if let reader {
            self.reader = nil
            reader.resume(returning: bytes)
        } else {
            output.append(bytes)
        }
    }

    /// If false, `write` waits. This is a network that does not take more data.
    func setAcceptsData(_ value: Bool) {
        acceptsData = value
        if value {
            writers.forEach { $0.resume() }
            writers = []
        }
    }
}

// MARK: - Replies

func packet(_ type: PacketType, _ id: UInt32, _ content: (inout PacketWriter) -> Void = { _ in }) -> [UInt8] {
    var writer = PacketWriter(type: type, id: id)
    content(&writer)
    return writer.finished()
}

func status(_ id: UInt32, _ code: UInt32, _ text: String = "text") -> [UInt8] {
    packet(.status, id) {
        $0.append(code)
        $0.append(text)
        $0.append("en")
    }
}

func names(_ id: UInt32, _ names: [(String, UInt32)]) -> [UInt8] {
    packet(.name, id) {
        $0.append(UInt32(names.count))
        for (name, mode) in names {
            $0.append(name)
            $0.append("")
            $0.append(Attributes(permissions: mode))
        }
    }
}

func waitUntil(_ condition: () async -> Bool) async throws {
    for _ in 0..<2000 {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(2))
    }
    throw SFTPError.failure("The condition did not become true.")
}

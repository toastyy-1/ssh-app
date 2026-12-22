import Foundation
import TernCore

// The SFTP protocol, version 3 (draft-ietf-secsh-filexfer-02), with the OpenSSH extensions from its file `PROTOCOL`.
// This file has only data types and parsers. All bytes that come in are hostile until they are checked.

enum PacketType: UInt8 {
    case initialize = 1
    case version = 2
    case open = 3
    case close = 4
    case read = 5
    case write = 6
    case lstat = 7
    case fstat = 8
    case fsetstat = 10
    case opendir = 11
    case readdir = 12
    case remove = 13
    case mkdir = 14
    case rmdir = 15
    case realpath = 16
    case stat = 17
    case setstat = 9
    case rename = 18
    case readlink = 19
    case status = 101
    case handle = 102
    case data = 103
    case name = 104
    case attributes = 105
    case extended = 200
}

struct OpenFlags: OptionSet {
    let rawValue: UInt32
    static let read = OpenFlags(rawValue: 1)
    static let write = OpenFlags(rawValue: 2)
    static let create = OpenFlags(rawValue: 8)
    /// Fail if the file exists. This also refuses a link.
    static let exclusive = OpenFlags(rawValue: 32)
}

// MARK: - Writing

struct PacketWriter {
    private(set) var bytes: [UInt8] = []

    /// Room for the length, the type and the request number is part of the packet.
    init(type: PacketType, id: UInt32) {
        append(UInt32(0))
        bytes.append(type.rawValue)
        append(id)
    }

    mutating func append(_ value: UInt32) {
        withUnsafeBytes(of: value.bigEndian) { bytes.append(contentsOf: $0) }
    }

    mutating func append(_ value: UInt64) {
        withUnsafeBytes(of: value.bigEndian) { bytes.append(contentsOf: $0) }
    }

    mutating func append(_ value: [UInt8]) {
        append(UInt32(value.count))
        bytes.append(contentsOf: value)
    }

    mutating func append(_ value: String) {
        append(Array(value.utf8))
    }

    mutating func append(_ value: Attributes) {
        var flags: UInt32 = 0
        if value.owner != nil { flags |= Attributes.ownerFlag }
        if value.permissions != nil { flags |= Attributes.permissionsFlag }
        append(flags)
        if let owner = value.owner {
            append(owner.user)
            append(owner.group)
        }
        if let permissions = value.permissions { append(permissions) }
    }

    /// The complete packet with its length.
    func finished() -> [UInt8] {
        var bytes = bytes
        withUnsafeBytes(of: UInt32(bytes.count - 4).bigEndian) { bytes.replaceSubrange(0..<4, with: $0) }
        return bytes
    }
}

// MARK: - Reading

/// Cuts the byte stream into packets.
struct FrameBuffer {
    /// OpenSSH uses 256 KiB for the complete packet. We ask for much smaller blocks.
    static let maximumLength = 256 * 1024 + 1024

    private var buffer: [UInt8] = []
    private var start = 0

    mutating func append(_ bytes: [UInt8]) {
        if start > 0 {
            buffer.removeFirst(start)
            start = 0
        }
        buffer.append(contentsOf: bytes)
    }

    /// The next packet without its length, or nil if it is not complete.
    mutating func next() throws(SFTPError) -> [UInt8]? {
        guard buffer.count - start >= 4 else { return nil }
        let length = buffer[start..<start + 4].reduce(0) { $0 << 8 | Int($1) }
        // Each packet has at least a type and a number of 4 bytes.
        guard length >= 5 else { throw .protocolError("The server sent a packet that is too short.") }
        guard length <= Self.maximumLength else {
            throw .protocolError(
                "The server sent a packet that is too long. Maybe a start file of its shell prints text."
            )
        }
        guard buffer.count - start - 4 >= length else { return nil }
        let packet = Array(buffer[start + 4..<start + 4 + length])
        start += 4 + length
        return packet
    }
}

struct PacketReader {
    private var rest: ArraySlice<UInt8>

    init(_ bytes: ArraySlice<UInt8>) {
        rest = bytes
    }

    var isAtEnd: Bool { rest.isEmpty }
    var count: Int { rest.count }

    private mutating func take(_ count: Int) throws(SFTPError) -> ArraySlice<UInt8> {
        guard count <= rest.count else { throw .protocolError("The server sent a damaged packet.") }
        defer { rest = rest.dropFirst(count) }
        return rest.prefix(count)
    }

    mutating func uint32() throws(SFTPError) -> UInt32 {
        try take(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    mutating func uint64() throws(SFTPError) -> UInt64 {
        try take(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func string() throws(SFTPError) -> [UInt8] {
        Array(try take(Int(try uint32())))
    }

    mutating func attributes() throws(SFTPError) -> Attributes {
        var result = Attributes()
        let flags = try uint32()
        // An unknown flag means unknown fields, and then nothing after it can be read correctly.
        guard flags & ~Attributes.knownFlags == 0 else {
            throw .protocolError("The server sent unknown file attributes.")
        }
        if flags & Attributes.sizeFlag != 0 { result.size = try uint64() }
        if flags & Attributes.ownerFlag != 0 { result.owner = .init(user: try uint32(), group: try uint32()) }
        if flags & Attributes.permissionsFlag != 0 { result.permissions = try uint32() }
        if flags & Attributes.timesFlag != 0 {
            _ = try uint32()
            result.modifiedAt = try uint32()
        }
        if flags & Attributes.extendedFlag != 0 {
            // Each round takes at least 8 bytes, so a wrong number ends with an error and not with a long loop.
            for _ in 0..<(try uint32()) {
                _ = try string()
                _ = try string()
            }
        }
        return result
    }
}

struct Attributes: Equatable, Sendable {
    struct Owner: Equatable, Sendable { var user, group: UInt32 }

    static let sizeFlag: UInt32 = 1
    static let ownerFlag: UInt32 = 2
    static let permissionsFlag: UInt32 = 4
    static let timesFlag: UInt32 = 8
    static let extendedFlag: UInt32 = 0x8000_0000
    static let knownFlags = sizeFlag | ownerFlag | permissionsFlag | timesFlag | extendedFlag

    var size: UInt64?
    var owner: Owner?
    /// The complete Unix mode with the file type.
    var permissions: UInt32?
    var modifiedAt: UInt32?

    /// `longName` is the line of `ls -l` in a listing. Some small servers send the file type only there.
    func kind(longName: [UInt8] = []) -> RemoteFile.Kind {
        switch (permissions ?? 0) & 0o170000 {
        case 0o100000: return .file
        case 0o040000: return .directory
        case 0o120000: return .link
        case 0:
            switch longName.first {
            case UInt8(ascii: "-"): return .file
            case UInt8(ascii: "d"): return .directory
            case UInt8(ascii: "l"): return .link
            default: return .other
            }
        default: return .other
        }
    }

    /// False for a folder, a device, a pipe and so on. True if the server does not tell the type.
    var canBeRegularFile: Bool {
        [0, 0o100000].contains((permissions ?? 0) & 0o170000)
    }
}

/// The content of a reply.
enum Reply: Sendable {
    struct Name: Sendable {
        var name, longName: [UInt8]
        var attributes: Attributes
    }

    case status(Status)
    case handle([UInt8])
    case data([UInt8])
    case names([Name])
    case attributes(Attributes)

    struct Status: Sendable {
        static let ok: UInt32 = 0
        static let endOfFile: UInt32 = 1
        var code: UInt32
        var message: String

        var error: SFTPError {
            switch code {
            case 2: return .notFound
            case 3: return .permissionDenied
            case 8: return .unsupported
            default: return .failure(message.isEmpty ? "The server reported error \(code)." : message)
            }
        }
    }

    /// Extra bytes at the end of a reply are ignored, because some servers add fields.
    static func parse(_ packet: [UInt8]) throws(SFTPError) -> (id: UInt32, reply: Reply) {
        var reader = PacketReader(packet.dropFirst())
        let id = try reader.uint32()
        switch packet.first.flatMap(PacketType.init) {
        case .status:
            let code = try reader.uint32()
            // Very old servers send no message.
            let message = reader.isAtEnd ? [] : try reader.string()
            return (id, .status(Status(code: code, message: UntrustedText.singleLine(RemotePath.text(message)))))
        case .handle:
            let handle = try reader.string()
            guard handle.count <= 256 else { throw .protocolError("The server sent a handle that is too long.") }
            return (id, .handle(handle))
        case .data:
            return (id, .data(try reader.string()))
        case .name:
            let count = try reader.uint32()
            // One entry has at least three fields of 4 bytes. Check first, so that a false number costs no memory.
            guard Int(count) <= reader.count / 12 else {
                throw .protocolError("The server sent a damaged file list.")
            }
            var names: [Name] = []
            names.reserveCapacity(Int(count))
            for _ in 0..<count {
                names.append(
                    Name(name: try reader.string(), longName: try reader.string(), attributes: try reader.attributes())
                )
            }
            return (id, .names(names))
        case .attributes:
            return (id, .attributes(try reader.attributes()))
        default:
            throw .protocolError("The server sent an unknown packet.")
        }
    }
}

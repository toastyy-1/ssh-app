import Foundation

/// Reads the SSH wire format (RFC 4251, section 5). Each function returns nil if the data is too short, and never reads
/// outside the buffer. The results point into the buffer.
struct WireReader {
    private(set) var rest: UnsafeRawBufferPointer

    init(_ bytes: UnsafeRawBufferPointer) {
        rest = bytes
    }

    var isAtEnd: Bool { rest.isEmpty }

    mutating func bytes(_ count: Int) -> UnsafeRawBufferPointer? {
        guard count >= 0, count <= rest.count else { return nil }
        let result = UnsafeRawBufferPointer(rebasing: rest[..<count])
        rest = UnsafeRawBufferPointer(rebasing: rest[count...])
        return result
    }

    mutating func uint32() -> UInt32? {
        bytes(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } }
    }

    mutating func string() -> UnsafeRawBufferPointer? {
        uint32().flatMap { bytes(Int($0)) }
    }

    /// A string that names something: printable ASCII and short.
    mutating func name() -> String? {
        guard let bytes = string(), (1...64).contains(bytes.count), bytes.allSatisfy({ (0x21...0x7e).contains($0) })
        else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// A positive integer, without the zeros at the start.
    mutating func positiveInteger() -> UnsafeRawBufferPointer? {
        guard let bytes = string(), let first = bytes.first, first < 0x80 else { return nil }
        return UnsafeRawBufferPointer(rebasing: bytes.drop { $0 == 0 })
    }
}

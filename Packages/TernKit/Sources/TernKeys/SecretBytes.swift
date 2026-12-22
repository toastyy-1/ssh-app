import CBcryptPBKDF
import Foundation

/// Bytes that are overwritten with zeros when the value ends.
///
/// The type cannot be copied, so there is only one place in memory to clear. An array does not have this property:
/// it can make copies that nobody clears.
struct SecretBytes: ~Copyable {
    private let storage: UnsafeMutableRawBufferPointer
    /// The part of the storage that holds data.
    private(set) var count: Int

    /// All bytes are zero.
    init(count: Int) {
        storage = .allocate(byteCount: count, alignment: 16)
        storage.initializeMemory(as: UInt8.self, repeating: 0)
        self.count = count
    }

    init(utf8 text: String) {
        self.init(count: text.utf8.count)
        storage.copyBytes(from: text.utf8)
    }

    /// Takes the content of a buffer that a decryption function returned, and clears that buffer.
    ///
    /// Use this only for new buffers. The `rawRepresentation` of a key can share its memory with the key.
    init(moving data: inout Data) {
        self.init(count: data.count)
        storage.copyBytes(from: data)
        data.withUnsafeMutableBytes { tern_wipe($0.baseAddress, $0.count) }
    }

    deinit {
        tern_wipe(storage.baseAddress, storage.count)
        storage.deallocate()
    }

    mutating func shrink(to count: Int) {
        precondition(count <= self.count)
        self.count = count
    }

    func withBytes<Result: ~Copyable, Failure: Error>(
        _ body: (UnsafeRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try body(UnsafeRawBufferPointer(rebasing: storage[..<count]))
    }

    mutating func withMutableBytes<Result: ~Copyable, Failure: Error>(
        _ body: (UnsafeMutableRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try body(UnsafeMutableRawBufferPointer(rebasing: storage[..<count]))
    }
}

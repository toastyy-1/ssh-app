/// A two-way byte stream inside an SSH connection. `TernSSH` implements it, `TernSFTP` uses it.
///
/// The reader pulls the data. If nobody reads, the SSH window closes and the server must wait. Thus the peer cannot
/// fill the memory.
public protocol ByteStreamChannel: Sendable {
    /// Waits for data. Returns nil at the end of the stream. Only one task may read at a time.
    func read() async throws -> [UInt8]?
    /// Returns when the transport accepted the data.
    func write(_ bytes: [UInt8]) async throws
    func close() async
}

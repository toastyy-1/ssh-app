import Foundation

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A new file on this device that gets its final name only when it is complete.
///
/// It is in the same folder as the final file. Thus the move is one atomic step, and iOS gives the new file the Data
/// Protection class of the folder.
struct PartialLocalFile {
    private let handle: FileHandle
    private let path: String
    private let finalPath: String

    init(for target: URL) throws(SFTPError) {
        guard target.isFileURL else { throw .localFile("The target is not a file.") }
        finalPath = target.path(percentEncoded: false)
        path = target.deletingLastPathComponent().appending(path: ".tern-\(UUID().uuidString)")
            .path(percentEncoded: false)
        // Only this app can read the file, and a file or a link with the same name is never used.
        let descriptor = Self.open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw .lastSystemError() }
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    // `open` has a variable number of arguments, and the member names hide the global functions.
    private static func open(_ path: String, _ flags: Int32, _ mode: mode_t) -> Int32 {
        #if canImport(Darwin)
        Darwin.open(path, flags, mode)
        #else
        Glibc.open(path, flags, mode)
        #endif
    }

    func write(_ bytes: [UInt8]) throws(SFTPError) {
        do { try handle.write(contentsOf: bytes) } catch { throw .local(error) }
    }

    /// Replaces an existing file.
    func finish() throws(SFTPError) {
        do { try handle.close() } catch { throw .local(error) }
        guard rename(path, finalPath) == 0 else { throw .lastSystemError() }
    }

    func discard() {
        try? handle.close()
        unlink(path)
    }
}

/// Reads a local file in blocks.
struct LocalSource {
    let size: UInt64
    private let handle: FileHandle

    init(_ url: URL) throws(SFTPError) {
        guard url.isFileURL else { throw .localFile("The source is not a file.") }
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw .local(error) }
        var status = stat()
        guard fstat(handle.fileDescriptor, &status) == 0 else { throw .lastSystemError() }
        guard status.st_mode & S_IFMT == S_IFREG else { throw .localFile("The source is not a file.") }
        size = UInt64(max(0, status.st_size))
    }

    /// The next block, or nil at the end.
    func next(_ count: Int) throws(SFTPError) -> [UInt8]? {
        do {
            guard let data = try handle.read(upToCount: count), !data.isEmpty else { return nil }
            return Array(data)
        } catch {
            throw .local(error)
        }
    }

    func close() {
        try? handle.close()
    }
}

extension SFTPError {
    fileprivate static func local(_ error: any Error) -> SFTPError {
        .localFile(error.localizedDescription)
    }

    fileprivate static func lastSystemError() -> SFTPError {
        .localFile(String(cString: strerror(errno)))
    }
}

import Foundation
import TernKeys

nonisolated enum KeyFileReader {
    /// The largest private key that Tern supports is much smaller.
    static let maximumBytes = 64 * 1024

    /// Reads a file that the user selected. iOS gives access to it only for a short time.
    static func text(at url: URL) throws -> String {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes, let text = String(data: data, encoding: .utf8) else {
            throw KeyImportError.notAPrivateKey
        }
        return text
    }

    /// An encrypted key needs a slow calculation by design, so it must not run on the main thread.
    @concurrent static func key(from text: String, passphrase: String?) async throws -> SoftwareKey {
        try SoftwareKey(openSSHText: text, passphrase: passphrase)
    }
}

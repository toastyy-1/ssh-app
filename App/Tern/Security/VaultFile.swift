import Foundation

/// Reads and writes the encrypted file. It does not know what is in it.
struct VaultFile {
    let url: URL

    static var standard: VaultFile {
        VaultFile(url: URL.applicationSupportDirectory.appending(path: "vault.tern"))
    }

    /// This also works while the phone is locked: Data Protection hides the contents of a file, not its name.
    var exists: Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    func read() throws -> Data {
        try Data(contentsOf: url)
    }

    /// Replaces the file in one step. If this throws, the old file is still there.
    func write(_ data: Data) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try excludeFromBackup(folder)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        // The atomic write makes a new file, and the new file does not have the attribute. The folder already keeps
        // the file out of the backup, so an error here is not a reason to report a failed save.
        try? excludeFromBackup(url)
    }

    func delete() throws {
        if exists { try FileManager.default.removeItem(at: url) }
    }

    private func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}

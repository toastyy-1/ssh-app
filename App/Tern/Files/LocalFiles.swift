import Foundation

/// Files from servers on this iPhone.
nonisolated enum LocalFiles {
    /// This is not `Documents`: the Files app and a computer could show that folder without the app lock.
    static var downloads: URL { .applicationSupportDirectory.appending(path: "Downloads", directoryHint: .isDirectory) }
    /// Copies for the quick preview. The app deletes them when the preview closes.
    static var previews: URL { .temporaryDirectory.appending(path: "Previews", directoryHint: .isDirectory) }
    /// Downloads and uploads that are not complete.
    static var transfers: URL { .temporaryDirectory.appending(path: "Transfers", directoryHint: .isDirectory) }

    /// Makes a new private folder in `parent`. Each file gets its own folder, so names cannot collide.
    static func makeFolder(in parent: URL) throws -> URL {
        let folder = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        // New files in the folder inherit its protection, so there is no moment without protection.
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]
        )
        return folder
    }

    /// Encrypts the file while the phone is locked, and keeps it out of iCloud backups.
    static func protect(_ file: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path(percentEncoded: false)
        )
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }

    /// Moves a complete download to `folder` under a free name. `moveItem` fails if the name is in use, so another
    /// file never disappears.
    static func moveDownload(_ file: URL, named name: String, to folder: URL = downloads) throws -> URL {
        try protect(file)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]
        )
        try protect(folder)
        let free = NameCollision.freeName(for: name) {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
        }
        let target = folder.appending(path: free, directoryHint: .notDirectory)
        try FileManager.default.moveItem(at: file, to: target)
        return target
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// Call this at each start of the app and when the vault locks.
    static func removePreviews() { remove(previews) }

    /// Call this at each start of the app. During a session it would stop the transfers.
    static func removeTemporaryFiles() {
        remove(previews)
        remove(transfers)
    }
}

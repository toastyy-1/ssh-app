import Foundation

/// Files and preferences outside the vault.
enum LocalData {
    /// Removes downloads, temporary files, caches and preferences.
    static func erase() throws {
        SettingsStore.standard.removeAll()
        // iOS itself can write there, for example the size of a panel.
        if let bundle = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundle)
        }
        // iOS itself uses the cache folder, and some of its files refuse to go. That is not an error for the user.
        try? eraseContents(of: .cachesDirectory)
        try eraseContents(of: .temporaryDirectory)
        try eraseContents(of: LocalFiles.downloads)
        try eraseContents(of: .documentsDirectory)
    }

    private static func eraseContents(of folder: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        for item in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try files.removeItem(at: item)
        }
    }

    /// Call this first in `TernApp.init`, before `Preferences` and `Vault` exist. The launch argument
    /// `-uitest-reset` gives each UI test a clean start. The code is only in debug builds for the simulator.
    static func eraseIfUITestAsks() {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.arguments.contains("-uitest-reset") else { return }
        try? KeychainStore().deleteAll()
        try? VaultFile.standard.delete()
        try? erase()
        #endif
    }
}

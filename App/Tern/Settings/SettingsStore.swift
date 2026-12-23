import Foundation

/// A small property list for settings that are not sensitive.
///
/// This is not `UserDefaults`, because iOS puts `UserDefaults` into the iCloud backup, and an app cannot prevent that.
/// Nothing of Tern may be in a cloud, so this file is excluded from the backup.
final class SettingsStore {
    static let standard = SettingsStore(file: URL.applicationSupportDirectory.appending(path: "settings.plist"))

    /// Nil = only in memory, for tests.
    private let file: URL?
    private var values: [String: Any]

    init(file: URL?) {
        self.file = file
        let data = file.flatMap { try? Data(contentsOf: $0) } ?? Data()
        values = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }

    func object(forKey key: String) -> Any? { values[key] }
    func data(forKey key: String) -> Data? { values[key] as? Data }

    /// The value must be a property list type.
    func set(_ value: Any, forKey key: String) {
        values[key] = value
        save()
    }

    func removeObject(forKey key: String) {
        guard values.removeValue(forKey: key) != nil else { return }
        save()
    }

    func removeAll() {
        values = [:]
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    /// If this fails, the setting is lost at the next start. That is not a reason to stop the user.
    private func save() {
        guard let file,
            let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The app reads the settings before the user unlocks the vault, so the class is not `complete`.
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = file
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try? url.setResourceValues(attributes)
    }
}

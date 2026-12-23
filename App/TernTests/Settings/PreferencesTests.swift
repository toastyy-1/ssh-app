import Foundation
import Testing

@testable import Tern

@Suite struct PreferencesTests {
    private func withDefaults(_ body: (SettingsStore) throws -> Void) throws {
        try body(SettingsStore(file: nil))
    }

    @Test func fileSurvivesARestartAndIsNotInTheBackup() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "settings.plist")
        Preferences(defaults: SettingsStore(file: file)).fontSize = 17
        #expect(Preferences(defaults: SettingsStore(file: file)).fontSize == 17)
        #expect(try URL(filePath: file.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        try Data("damaged".utf8).write(to: file)
        #expect(Preferences(defaults: SettingsStore(file: file)).fontSize == Preferences.defaultFontSize)
    }

    @Test func safeDefaultValues() throws {
        try withDefaults { defaults in
            let preferences = Preferences(defaults: defaults)
            #expect(!preferences.allowsClipboardWrite)
            #expect(preferences.confirmsMultilinePaste)
            #expect(!preferences.checksForUpdates)
            #expect(preferences.lockDelay == .immediately)
            #expect(preferences.fontSize == 13)
        }
    }

    @Test func valuesSurviveARestart() throws {
        try withDefaults { defaults in
            let first = Preferences(defaults: defaults)
            first.lockDelay = .fiveMinutes
            first.fontSize = 17
            first.cursorStyle = .bar
            first.appearance = .dark
            first.confirmsMultilinePaste = false
            first.scrollbackLines = 10_000
            let second = Preferences(defaults: defaults)
            #expect(second.lockDelay == .fiveMinutes)
            #expect(second.fontSize == 17)
            #expect(second.cursorStyle == .bar)
            #expect(second.appearance == .dark)
            #expect(!second.confirmsMultilinePaste)
            #expect(second.scrollbackLines == 10_000)
        }
    }

    @Test func damagedValuesBecomeDefaults() throws {
        try withDefaults { defaults in
            defaults.set("never", forKey: "lockDelay")
            defaults.set("circle", forKey: "cursorStyle")
            defaults.set("", forKey: "themeID")
            defaults.set("large", forKey: "fontSize")
            defaults.set(5_000_000, forKey: "scrollbackLines")
            defaults.set("maybe", forKey: "allowsClipboardWrite")
            let preferences = Preferences(defaults: defaults)
            #expect(preferences.lockDelay == .immediately)
            #expect(preferences.cursorStyle == .block)
            #expect(preferences.themeID == Preferences.defaultThemeID)
            #expect(preferences.fontSize == 13)
            #expect(preferences.scrollbackLines == 50_000)
            #expect(!preferences.allowsClipboardWrite)
        }
    }

    @Test(arguments: [(1, 8), (100, 28), (.nan, 13), (.infinity, 13), (14.5, 14.5)] as [(Double, Double)])
    func fontSizeStaysInRange(_ value: Double, _ result: Double) throws {
        try withDefaults { defaults in
            let preferences = Preferences(defaults: defaults)
            preferences.fontSize = value
            #expect(preferences.fontSize == result)
            #expect(Preferences(defaults: defaults).fontSize == result)
        }
    }

    @Test func resetRemovesStoredValues() throws {
        try withDefaults { defaults in
            let preferences = Preferences(defaults: defaults)
            preferences.allowsClipboardWrite = true
            preferences.fontSize = 20
            preferences.reset()
            #expect(!preferences.allowsClipboardWrite)
            #expect(preferences.fontSize == 13)
            #expect(defaults.object(forKey: "allowsClipboardWrite") == nil)
            #expect(defaults.object(forKey: "fontSize") == nil)
        }
    }
}

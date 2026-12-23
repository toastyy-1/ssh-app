import Foundation
import Observation

/// Settings that are not sensitive. They are not in the vault, so the app can read them while it is locked.
///
/// Values from storage are not trusted: a damaged or old value becomes the default or the nearest permitted value.
@Observable final class Preferences {
    static let fontSizes: ClosedRange<Double> = 8...28
    static let defaultFontSize = 13.0
    static let scrollbackChoices = [1_000, 5_000, 10_000, 50_000]
    static let defaultScrollback = 5_000
    static let defaultThemeID = "tern"

    var lockDelay: LockDelay { didSet { save(lockDelay.rawValue, .lockDelay) } }
    var themeID: String { didSet { save(themeID, .themeID) } }
    var fontSize: Double {
        didSet {
            let valid = Self.validFontSize(fontSize)
            // This assignment runs `didSet` again, and the second run saves the value.
            if valid != fontSize { fontSize = valid } else { save(fontSize, .fontSize) }
        }
    }
    var cursorStyle: CursorStyle { didSet { save(cursorStyle.rawValue, .cursorStyle) } }
    var cursorBlinks: Bool { didSet { save(cursorBlinks, .cursorBlinks) } }
    var scrollbackLines: Int {
        didSet {
            let valid = Self.validScrollback(scrollbackLines)
            if valid != scrollbackLines { scrollbackLines = valid } else { save(scrollbackLines, .scrollbackLines) }
        }
    }
    var allowsClipboardWrite: Bool { didSet { save(allowsClipboardWrite, .allowsClipboardWrite) } }
    var confirmsMultilinePaste: Bool { didSet { save(confirmsMultilinePaste, .confirmsMultilinePaste) } }
    var hapticsEnabled: Bool { didSet { save(hapticsEnabled, .hapticsEnabled) } }
    var keepsScreenOn: Bool { didSet { save(keepsScreenOn, .keepsScreenOn) } }
    var checksForUpdates: Bool { didSet { save(checksForUpdates, .checksForUpdates) } }
    var appearance: Appearance { didSet { save(appearance.rawValue, .appearance) } }
    var hostOrder: HostOrder { didSet { save(hostOrder.rawValue, .hostOrder) } }

    @ObservationIgnored private let defaults: SettingsStore

    init(defaults: SettingsStore = .standard) {
        self.defaults = defaults
        let stored = Stored(defaults)
        lockDelay = stored.lockDelay
        themeID = stored.themeID
        fontSize = stored.fontSize
        cursorStyle = stored.cursorStyle
        cursorBlinks = stored.cursorBlinks
        scrollbackLines = stored.scrollbackLines
        allowsClipboardWrite = stored.allowsClipboardWrite
        confirmsMultilinePaste = stored.confirmsMultilinePaste
        hapticsEnabled = stored.hapticsEnabled
        keepsScreenOn = stored.keepsScreenOn
        checksForUpdates = stored.checksForUpdates
        appearance = stored.appearance
        hostOrder = stored.hostOrder
    }

    /// Goes back to the default values, also in storage.
    func reset() {
        let initial = Stored(nil)
        lockDelay = initial.lockDelay
        themeID = initial.themeID
        fontSize = initial.fontSize
        cursorStyle = initial.cursorStyle
        cursorBlinks = initial.cursorBlinks
        scrollbackLines = initial.scrollbackLines
        allowsClipboardWrite = initial.allowsClipboardWrite
        confirmsMultilinePaste = initial.confirmsMultilinePaste
        hapticsEnabled = initial.hapticsEnabled
        keepsScreenOn = initial.keepsScreenOn
        checksForUpdates = initial.checksForUpdates
        appearance = initial.appearance
        hostOrder = initial.hostOrder
        Key.allCases.forEach { defaults.removeObject(forKey: $0.rawValue) }
    }

    static func validFontSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultFontSize }
        return min(max(value, fontSizes.lowerBound), fontSizes.upperBound)
    }

    static func validScrollback(_ value: Int) -> Int {
        min(max(value, scrollbackChoices[0]), scrollbackChoices[scrollbackChoices.count - 1])
    }

    enum Key: String, CaseIterable {
        case lockDelay, themeID, fontSize, cursorStyle, cursorBlinks, scrollbackLines, allowsClipboardWrite
        case confirmsMultilinePaste, hapticsEnabled, keepsScreenOn, checksForUpdates, appearance, hostOrder
    }

    private func save(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}

/// The values in storage after the checks. Without `defaults`, these are the default values.
private struct Stored {
    var lockDelay = LockDelay.immediately
    var themeID = Preferences.defaultThemeID
    var fontSize = Preferences.defaultFontSize
    var cursorStyle = CursorStyle.block
    var cursorBlinks = false
    var scrollbackLines = Preferences.defaultScrollback
    var allowsClipboardWrite = false
    var confirmsMultilinePaste = true
    var hapticsEnabled = true
    var keepsScreenOn = false
    var checksForUpdates = false
    var appearance = Appearance.system
    var hostOrder = HostOrder.name

    init(_ defaults: SettingsStore?) {
        guard let defaults else { return }
        func value<T>(_ key: Preferences.Key, _ type: T.Type) -> T? {
            defaults.object(forKey: key.rawValue) as? T
        }
        lockDelay = value(.lockDelay, String.self).flatMap(LockDelay.init(rawValue:)) ?? lockDelay
        if let id = value(.themeID, String.self), !id.isEmpty, id.count <= 100 { themeID = id }
        fontSize = value(.fontSize, Double.self).map(Preferences.validFontSize) ?? fontSize
        cursorStyle = value(.cursorStyle, String.self).flatMap(CursorStyle.init(rawValue:)) ?? cursorStyle
        cursorBlinks = value(.cursorBlinks, Bool.self) ?? cursorBlinks
        scrollbackLines = value(.scrollbackLines, Int.self).map(Preferences.validScrollback) ?? scrollbackLines
        allowsClipboardWrite = value(.allowsClipboardWrite, Bool.self) ?? allowsClipboardWrite
        confirmsMultilinePaste = value(.confirmsMultilinePaste, Bool.self) ?? confirmsMultilinePaste
        hapticsEnabled = value(.hapticsEnabled, Bool.self) ?? hapticsEnabled
        keepsScreenOn = value(.keepsScreenOn, Bool.self) ?? keepsScreenOn
        checksForUpdates = value(.checksForUpdates, Bool.self) ?? checksForUpdates
        appearance = value(.appearance, String.self).flatMap(Appearance.init(rawValue:)) ?? appearance
        hostOrder = value(.hostOrder, String.self).flatMap(HostOrder.init(rawValue:)) ?? hostOrder
    }
}

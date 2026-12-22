import Foundation

/// The time between leaving the app and the moment when the vault locks.
nonisolated enum LockDelay: String, CaseIterable, Identifiable, Sendable {
    case immediately, oneMinute, fiveMinutes, fifteenMinutes

    var id: Self { self }

    var duration: Duration { .seconds(seconds) }

    var seconds: Int {
        switch self {
        case .immediately: 0
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .fifteenMinutes: 900
        }
    }

    var title: String {
        switch self {
        case .immediately: "Immediately"
        case .oneMinute: "After 1 Minute"
        case .fiveMinutes: "After 5 Minutes"
        case .fifteenMinutes: "After 15 Minutes"
        }
    }
}

nonisolated enum CursorStyle: String, CaseIterable, Identifiable, Sendable {
    case block, bar, underline

    var id: Self { self }

    var title: String {
        switch self {
        case .block: "Block"
        case .bar: "Bar"
        case .underline: "Underline"
        }
    }
}

nonisolated enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

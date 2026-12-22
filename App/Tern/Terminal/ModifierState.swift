import Foundation

/// The state of the ctrl and alt keys in the key bar. A tap is for one key. A double tap locks the modifier.
nonisolated struct ModifierState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case off, once, locked
    }

    static let doubleTapTime: TimeInterval = 0.35

    private(set) var phase: Phase = .off
    private var lastTap: TimeInterval = -.infinity

    var isOn: Bool { phase != .off }

    mutating func tap(at time: TimeInterval) {
        let isDoubleTap = time - lastTap < Self.doubleTapTime
        lastTap = time
        switch phase {
        case .off: phase = .once
        case .once: phase = isDoubleTap ? .locked : .off
        case .locked: phase = .off
        }
    }

    /// Call this after a key used the modifier.
    mutating func consume() {
        if phase == .once { phase = .off }
    }

    mutating func turnOff() {
        phase = .off
    }
}

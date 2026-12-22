import Foundation

nonisolated enum ArrowDirection: CaseIterable, Sendable {
    case up, down, left, right

    var key: TerminalKey {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        }
    }
}

/// The geometry of the arrow pad.
nonisolated enum ArrowPadMath {
    /// A finger that moves less than this is a tap.
    static let dragThreshold: Double = 10
    /// The speed is highest at this distance from the start.
    static let fullDistance: Double = 70

    /// The direction of the larger part of a movement. Nil inside the dead zone.
    static func direction(x: Double, y: Double, threshold: Double = dragThreshold) -> ArrowDirection? {
        guard hypot(x, y) >= threshold else { return nil }
        if abs(x) > abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .down : .up
    }

    /// The time between two repeats in seconds: 0.25 near the start, 0.04 at the full distance.
    static func interval(distance: Double) -> Double {
        let part = min(max((distance - dragThreshold) / (fullDistance - dragThreshold), 0), 1)
        return 0.25 - (0.25 - 0.04) * part
    }
}

import Foundation

/// Unix permissions as text (`rwxr-xr-x`) and as an octal number (`755`).
nonisolated struct PermissionBits: Equatable, Sendable {
    enum Who: Int, CaseIterable, Identifiable, Sendable {
        case owner, group, others
        var id: Self { self }
        var title: String {
            switch self {
            case .owner: "Owner"
            case .group: "Group"
            case .others: "Others"
            }
        }
    }

    enum Right: Int, CaseIterable, Identifiable, Sendable {
        case read, write, execute
        var id: Self { self }
        var title: String {
            switch self {
            case .read: "Read"
            case .write: "Write"
            case .execute: "Run"
            }
        }
    }

    /// The lower 12 bits: set-user-ID, set-group-ID, sticky, and nine permission bits.
    private(set) var rawValue: UInt16

    init(_ rawValue: UInt16) { self.rawValue = rawValue & 0o7777 }

    /// Reads three or four octal digits. Returns nil for all other text.
    init?(octal: String) {
        guard (3...4).contains(octal.count), octal.allSatisfy({ ("0"..."7").contains($0) }),
            let value = UInt16(octal, radix: 8)
        else { return nil }
        rawValue = value
    }

    subscript(who: Who, right: Right) -> Bool {
        get { rawValue & Self.mask(who, right) != 0 }
        set { if newValue { rawValue |= Self.mask(who, right) } else { rawValue &= ~Self.mask(who, right) } }
    }

    /// Three digits, or four if a special bit is set.
    var octal: String {
        let digits = String(rawValue, radix: 8)
        return String(repeating: "0", count: max(0, 3 - digits.count)) + digits
    }

    /// As in `ls -l`, without the type letter.
    var text: String {
        var result = ""
        for (who, special) in [(Who.owner, 0o4000), (.group, 0o2000), (.others, 0o1000)] as [(Who, UInt16)] {
            result += self[who, .read] ? "r" : "-"
            result += self[who, .write] ? "w" : "-"
            let letter = who == .others ? "t" : "s"
            switch (rawValue & special != 0, self[who, .execute]) {
            case (true, true): result += letter
            case (true, false): result += letter.uppercased()
            case (false, true): result += "x"
            case (false, false): result += "-"
            }
        }
        return result
    }

    private static func mask(_ who: Who, _ right: Right) -> UInt16 {
        1 << UInt16((2 - who.rawValue) * 3 + (2 - right.rawValue))
    }
}

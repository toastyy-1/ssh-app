import Foundation

nonisolated struct KeyModifiers: OptionSet, Hashable, Sendable {
    let rawValue: Int
    static let shift = KeyModifiers(rawValue: 1)
    static let alt = KeyModifiers(rawValue: 2)
    static let control = KeyModifiers(rawValue: 4)

    /// The number that xterm puts in the escape sequence of a special key.
    fileprivate var xtermParameter: Int { rawValue + 1 }
}

nonisolated enum TerminalKey: Hashable, Sendable {
    case escape, tab, enter, backspace
    case up, down, left, right
    case home, end, pageUp, pageDown, insert, delete
    /// 1 to 12.
    case function(Int)
}

/// Turns keys and modifiers into the bytes that xterm sends. Programs on the server know these from the terminal type
/// `xterm-256color`.
nonisolated enum TerminalKeyEncoder {
    private static let escape: UInt8 = 0x1b

    /// The bytes for text from the keyboard.
    static func bytes(for text: String, modifiers: KeyModifiers) -> [UInt8] {
        var bytes: [UInt8] = []
        // One-shot modifiers belong to one key press. Longer text comes from dictation or a snippet.
        if modifiers.contains(.control), let byte = controlByte(for: text) {
            bytes = [byte]
        } else {
            bytes = Array(text.replacingOccurrences(of: "\r\n", with: "\r").utf8).map { $0 == 0x0a ? 0x0d : $0 }
        }
        return modifiers.contains(.alt) && !bytes.isEmpty ? [escape] + bytes : bytes
    }

    /// The control character for a key, for example 0x03 for `c`. Nil if there is none.
    static func controlByte(for text: String) -> UInt8? {
        guard text.utf8.count == 1, let byte = text.utf8.first else { return nil }
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"): return byte - 0x60
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): return byte - 0x40
        case UInt8(ascii: " "), UInt8(ascii: "@"), UInt8(ascii: "2"): return 0x00
        case UInt8(ascii: "["), UInt8(ascii: "3"): return 0x1b
        case UInt8(ascii: "\\"), UInt8(ascii: "4"), UInt8(ascii: "|"): return 0x1c
        case UInt8(ascii: "]"), UInt8(ascii: "5"): return 0x1d
        case UInt8(ascii: "^"), UInt8(ascii: "6"), UInt8(ascii: "~"): return 0x1e
        case UInt8(ascii: "_"), UInt8(ascii: "7"), UInt8(ascii: "/"), UInt8(ascii: "-"): return 0x1f
        case UInt8(ascii: "?"), UInt8(ascii: "8"): return 0x7f
        default: return nil
        }
    }

    /// The bytes for a special key.
    /// - Parameters:
    ///   - applicationCursor: the program asked for the other form of the arrow keys (DECCKM).
    ///   - disambiguatesEscape: the program uses the Kitty keyboard protocol, in which the escape key has its own
    ///     sequence. The other special keys are the same.
    static func bytes(
        for key: TerminalKey, modifiers: KeyModifiers = [], applicationCursor: Bool = false,
        disambiguatesEscape: Bool = false
    ) -> [UInt8] {
        switch key {
        case .escape where disambiguatesEscape:
            sequence(modifiers.isEmpty ? "[27u" : "[27;\(modifiers.xtermParameter)u")
        case .escape: withAlt([escape], modifiers)
        case .enter: withAlt([0x0d], modifiers)
        case .tab: modifiers.contains(.shift) ? sequence("[Z") : withAlt([0x09], modifiers)
        // Control and backspace exchange the two codes for "delete backward", as xterm does.
        case .backspace: withAlt([modifiers.contains(.control) ? 0x08 : 0x7f], modifiers)
        case .up: letter("A", modifiers, applicationCursor)
        case .down: letter("B", modifiers, applicationCursor)
        case .right: letter("C", modifiers, applicationCursor)
        case .left: letter("D", modifiers, applicationCursor)
        case .home: letter("H", modifiers, applicationCursor)
        case .end: letter("F", modifiers, applicationCursor)
        case .insert: number(2, modifiers)
        case .delete: number(3, modifiers)
        case .pageUp: number(5, modifiers)
        case .pageDown: number(6, modifiers)
        case .function(let index): function(index, modifiers)
        }
    }

    private static func sequence(_ text: String) -> [UInt8] { [escape] + Array(text.utf8) }

    private static func withAlt(_ bytes: [UInt8], _ modifiers: KeyModifiers) -> [UInt8] {
        modifiers.contains(.alt) ? [escape] + bytes : bytes
    }

    private static func letter(_ final: String, _ modifiers: KeyModifiers, _ applicationCursor: Bool) -> [UInt8] {
        if !modifiers.isEmpty { return sequence("[1;\(modifiers.xtermParameter)\(final)") }
        return sequence((applicationCursor ? "O" : "[") + final)
    }

    private static func number(_ code: Int, _ modifiers: KeyModifiers) -> [UInt8] {
        sequence(modifiers.isEmpty ? "[\(code)~" : "[\(code);\(modifiers.xtermParameter)~")
    }

    private static func function(_ index: Int, _ modifiers: KeyModifiers) -> [UInt8] {
        switch index {
        case 1...4:
            let final = ["P", "Q", "R", "S"][index - 1]
            return sequence(modifiers.isEmpty ? "O\(final)" : "[1;\(modifiers.xtermParameter)\(final)")
        case 5...12: return number([15, 17, 18, 19, 20, 21, 23, 24][index - 5], modifiers)
        default: return []
        }
    }
}

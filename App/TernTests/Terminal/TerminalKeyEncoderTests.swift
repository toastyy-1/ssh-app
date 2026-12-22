import Testing

@testable import Tern

struct TerminalKeyEncoderTests {
    private func text(_ key: TerminalKey, _ modifiers: KeyModifiers = [], application: Bool = false) -> String {
        let bytes = TerminalKeyEncoder.bytes(for: key, modifiers: modifiers, applicationCursor: application)
        return String(decoding: bytes, as: UTF8.self).replacing("\u{1b}", with: "^[")
    }

    @Test(arguments: [
        ("c", 0x03), ("C", 0x03), ("a", 0x01), ("z", 0x1a), ("[", 0x1b), (" ", 0x00), ("@", 0x00), ("\\", 0x1c),
        ("]", 0x1d), ("^", 0x1e), ("_", 0x1f), ("/", 0x1f), ("?", 0x7f),
    ] as [(String, UInt8)])
    func controlCharacters(_ key: String, _ byte: UInt8) {
        #expect(TerminalKeyEncoder.bytes(for: key, modifiers: .control) == [byte])
        #expect(TerminalKeyEncoder.bytes(for: key, modifiers: [.control, .alt]) == [0x1b, byte])
    }

    @Test func keysWithoutAControlCharacterStayTheSame() {
        #expect(TerminalKeyEncoder.bytes(for: "ä", modifiers: .control) == Array("ä".utf8))
        #expect(TerminalKeyEncoder.bytes(for: "=", modifiers: .control) == [0x3d])
        // Dictation gives complete words. Control must not change only a part.
        #expect(TerminalKeyEncoder.bytes(for: "cat", modifiers: .control) == Array("cat".utf8))
    }

    @Test func altSendsEscapeFirst() {
        #expect(TerminalKeyEncoder.bytes(for: "b", modifiers: .alt) == [0x1b, 0x62])
        #expect(TerminalKeyEncoder.bytes(for: "\n", modifiers: .alt) == [0x1b, 0x0d])
        #expect(TerminalKeyEncoder.bytes(for: "", modifiers: .alt).isEmpty)
    }

    @Test func returnIsOneCarriageReturn() {
        #expect(TerminalKeyEncoder.bytes(for: "\n", modifiers: []) == [0x0d])
        #expect(TerminalKeyEncoder.bytes(for: "\r\n", modifiers: []) == [0x0d])
    }

    @Test func arrows() {
        #expect(text(.up) == "^[[A")
        #expect(text(.up, application: true) == "^[OA")
        #expect(text(.right, .control) == "^[[1;5C")
        #expect(text(.left, .alt, application: true) == "^[[1;3D")
        #expect(text(.down, [.control, .alt, .shift]) == "^[[1;8B")
    }

    @Test func navigation() {
        #expect(text(.home) == "^[[H")
        #expect(text(.end, application: true) == "^[OF")
        #expect(text(.pageUp) == "^[[5~")
        #expect(text(.pageDown, .control) == "^[[6;5~")
        #expect(text(.insert) == "^[[2~")
        #expect(text(.delete) == "^[[3~")
    }

    @Test func functionKeys() {
        let all = (1...12).map { text(.function($0)) }
        #expect(
            all == [
                "^[OP", "^[OQ", "^[OR", "^[OS", "^[[15~", "^[[17~", "^[[18~", "^[[19~", "^[[20~", "^[[21~",
                "^[[23~", "^[[24~",
            ])
        #expect(text(.function(1), .shift) == "^[[1;2P")
        #expect(text(.function(5), .control) == "^[[15;5~")
        #expect(text(.function(13)).isEmpty)
    }

    @Test func simpleKeys() {
        #expect(text(.escape) == "^[")
        #expect(text(.escape, .alt) == "^[^[")
        #expect(text(.tab) == "\t")
        #expect(text(.tab, .shift) == "^[[Z")
        #expect(TerminalKeyEncoder.bytes(for: .backspace) == [0x7f])
        #expect(TerminalKeyEncoder.bytes(for: .backspace, modifiers: .alt) == [0x1b, 0x7f])
        #expect(TerminalKeyEncoder.bytes(for: .backspace, modifiers: .control) == [0x08])
        #expect(TerminalKeyEncoder.bytes(for: .escape, disambiguatesEscape: true) == Array("\u{1b}[27u".utf8))
    }
}

struct ModifierStateTests {
    @Test func oneTapIsForOneKey() {
        var state = ModifierState()
        state.tap(at: 10)
        #expect(state.phase == .once)
        state.consume()
        #expect(state.phase == .off)
    }

    @Test func twoFastTapsLock() {
        var state = ModifierState()
        state.tap(at: 10)
        state.tap(at: 10.2)
        #expect(state.phase == .locked)
        state.consume()
        #expect(state.phase == .locked)
        state.tap(at: 12)
        #expect(state.phase == .off)
    }

    @Test func aSlowSecondTapTurnsItOff() {
        var state = ModifierState()
        state.tap(at: 10)
        state.tap(at: 11)
        #expect(state.phase == .off)
    }
}

struct ArrowPadMathTests {
    @Test func directions() {
        #expect(ArrowPadMath.direction(x: 0, y: 0) == nil)
        #expect(ArrowPadMath.direction(x: 5, y: 5) == nil)
        #expect(ArrowPadMath.direction(x: 30, y: 10) == .right)
        #expect(ArrowPadMath.direction(x: -30, y: 10) == .left)
        #expect(ArrowPadMath.direction(x: 5, y: -30) == .up)
        #expect(ArrowPadMath.direction(x: 5, y: 30) == .down)
    }

    @Test func aLongerDragIsFaster() {
        let intervals = [0.0, 20, 40, 70, 500].map(ArrowPadMath.interval)
        #expect(intervals == intervals.sorted(by: >))
        #expect(abs(intervals[0] - 0.25) < 0.001)
        #expect(abs(intervals[4] - 0.04) < 0.001)
    }
}

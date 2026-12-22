import Foundation
import TernCore
import TernTerm
import Testing

@testable import Tern

/// What a server can and cannot make the emulator do.
@MainActor
struct TerminalControllerTests {
    private final class Input {
        var text = ""
    }

    private let input = Input()
    private let controller: TerminalController

    init() {
        controller = TerminalController(preferences: Preferences())
        controller.onInput = { [input] in input.text += String(decoding: $0, as: UTF8.self) }
    }

    private func feed(_ text: String) async {
        await controller.feed(Array(text.utf8))
        // The emulator sends its answers through the main queue.
        try? await Task.sleep(for: .milliseconds(30))
    }

    private var isBracketedPasteOn: Bool {
        controller.view.terminalInputStateSnapshot()?.bracketedPasteMode == true
    }

    @Test func theServerCannotReadThePasteboard() async {
        await feed("\u{1b}]52;c;?\u{07}")
        #expect(input.text.isEmpty)
        await feed("\u{1b}]5522;type=read;dGV4dC9wbGFpbg==\u{1b}\\")
        #expect(!input.text.contains("DATA"))
    }

    @Test func reportsNeverContainTextFromTheServer() async {
        await feed("\u{1b}]0;evil command\u{07}\u{1b}]2;evil command\u{07}\u{1b}[20t\u{1b}[21t")
        await feed("\u{1b}P$qevil command\u{1b}\\\u{1b}P+q6576696c\u{1b}\\")
        #expect(!input.text.contains("evil"))
        #expect(!input.text.contains("6576696c"))
    }

    @Test func theServerCannotReadTheScreenWithChecksums() async {
        await feed("secret\u{1b}[1;1;1;1;1;1*y")
        // The real checksum of a letter is never zero.
        #expect(input.text.isEmpty || input.text == "\u{1b}P1!~0000\u{1b}\\")
    }

    @Test func aMultilinePasteAsksFirst() async {
        controller.paste("one\ntwo")
        #expect(input.text.isEmpty)
        let paste = controller.pendingPaste
        #expect(paste?.report.lineCount == 2)
        if let paste { controller.confirmPaste(paste) }
        #expect(input.text == "one\rtwo")
        #expect(controller.pendingPaste == nil)
    }

    @Test func aShortPasteGoesDirectly() async {
        await feed("\u{1b}[?2004h")
        controller.paste("ls")
        #expect(input.text == "\u{1b}[200~ls\u{1b}[201~")
    }

    @Test func aModifierIsForOneKey() {
        controller.tapControl()
        controller.type("c")
        controller.type("c")
        #expect(input.text == "\u{03}c")
        controller.tapAlt()
        controller.press(.left)
        controller.press(.left)
        #expect(input.text == "\u{03}c\u{1b}[1;3D\u{1b}[D")
    }

    @Test func arrowsFollowTheApplicationMode() async {
        await feed("\u{1b}[?1h")
        controller.press(.up)
        #expect(input.text == "\u{1b}OA")
    }

    @Test func aNewShellStartsWithNormalModes() async {
        await feed("\u{1b}[?1049h\u{1b}[?1h\u{1b}[?2004h\u{1b}[?1003h\u{1b}[?1004h\u{1b}[=1u")
        controller.shellWillStart(isFirst: false, banner: nil)
        let state = controller.view.terminalInputStateSnapshot()
        #expect(state?.isAlternateBuffer == false)
        #expect(state?.applicationCursor == false)
        #expect(state?.bracketedPasteMode == false)
        #expect(state?.mouseMode == .off)
        #expect(state?.focusReportingEnabled == false)
        #expect(state?.keyboardEnhancementFlags.isEmpty == true)
    }

    @Test func theEndKeepsTheText() async {
        await feed("result\u{1b}[?1000h")
        controller.shellDidEnd()
        let snapshot = controller.view.terminalContentSnapshot(region: .viewport)
        #expect(snapshot?.rows.first?.text == "result")
        #expect(snapshot?.inputState.mouseMode == .off)
    }

    @Test func badLinksDoNotAsk() {
        controller.activateLink("file:///etc/passwd")
        #expect(controller.pendingLink == nil)
        #expect(controller.notice != nil)
        controller.activateLink("https://example.com")
        #expect(controller.pendingLink?.host == "example.com")
    }

    @Test func aLargeOutputArrivesComplete() async {
        let lines = (0..<3000).map { "line \($0)" }.joined(separator: "\r\n")
        await feed(lines)
        let rows = controller.view.terminalContentSnapshot(region: .viewport)?.rows.map(\.text) ?? []
        #expect(rows.last { !$0.isEmpty } == "line 2999")
    }
}

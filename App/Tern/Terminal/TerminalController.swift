import Foundation
import Observation
import TernCore
import TernSSH
import TernTerm
import UIKit

/// The emulator of one session, without knowledge about the connection.
@Observable
final class TerminalController {
    /// The keys ctrl and alt of the key bar.
    private(set) var control = ModifierState()
    private(set) var alt = ModifierState()
    /// True while the keyboard belongs to this terminal.
    private(set) var isFocused = false
    /// Text that waits for "Paste" or "Cancel".
    var pendingPaste: PendingPaste?
    /// A link that waits for "Open" or "Cancel".
    var pendingLink: LinkRequest?
    /// A short message, for example after the server used the pasteboard.
    private(set) var notice: TerminalNotice?

    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored let view: TernTerminalView

    @ObservationIgnored var onInput: ([UInt8]) -> Void = { _ in }
    @ObservationIgnored var onResize: (TerminalSize) -> Void = { _ in }
    @ObservationIgnored var onTitle: (String) -> Void = { _ in }

    @ObservationIgnored private var appearance: TerminalAppearance
    @ObservationIgnored private var lastBell = ContinuousClock.now
    @ObservationIgnored private let sizeFeedback = UISelectionFeedbackGenerator()

    init(preferences: Preferences) {
        self.preferences = preferences
        appearance = TerminalAppearance(preferences)
        view = TernTerminalView(fontSize: appearance.fontSize, scrollback: appearance.scrollbackLines)
        view.controller = self
        view.terminalDelegate = self
        applyTheme()
        applyCursor()
    }

    /// The size for the server.
    var size: TerminalSize {
        let dimensions = view.terminalDimensions
        return TerminalSize(columns: max(dimensions.cols, 1), rows: max(dimensions.rows, 1))
    }

    // MARK: Output

    /// Gives output of the server to the emulator in parts, so that the app can react to touches between them.
    func feed(_ bytes: [UInt8]) async {
        let chunk = 32 * 1024
        for start in stride(from: 0, to: bytes.count, by: chunk) {
            let began = ContinuousClock.now
            view.feed(byteArray: bytes[start..<min(start + chunk, bytes.count)])
            if ContinuousClock.now - began > .milliseconds(8) {
                // The emulator needed a complete frame. Leave time to draw.
                try? await Task.sleep(for: .milliseconds(4))
            } else {
                await Task.yield()
            }
        }
    }

    /// - Parameters:
    ///   - isFirst: false after a reconnect.
    ///   - banner: a message of the server, already cleaned.
    func shellWillStart(isFirst: Bool, banner: String?) {
        if !isFirst {
            let leavesAlternateScreen = view.terminalInputStateSnapshot()?.isAlternateBuffer == true
            view.feed(text: (leavesAlternateScreen ? "\u{1b}[?1049l" : "") + TerminalReset.forNewShell)
        }
        if isFirst, let banner, !banner.isEmpty {
            let lines = banner.replacingOccurrences(of: "\n", with: "\r\n")
            view.feed(text: "\u{1b}[2m" + lines + "\u{1b}[0m\r\n")
        }
    }

    /// The text stays on the screen, but touches must scroll and select again.
    func shellDidEnd() {
        view.feed(text: TerminalReset.afterEnd)
        control.turnOff()
        alt.turnOff()
        pendingPaste = nil
        blur()
    }

    /// The session is closed for ever.
    func close() {
        onInput = { _ in }
        onResize = { _ in }
        onTitle = { _ in }
        pendingLink = nil
        view.removeFromSuperview()
        view.updateUiClosed()
    }

    // MARK: Keys

    func tapControl() { control.tap(at: ProcessInfo.processInfo.systemUptime) }
    func tapAlt() { alt.tap(at: ProcessInfo.processInfo.systemUptime) }

    /// The modifiers for the key that comes now. One-shot modifiers turn off.
    func takeModifiers() -> KeyModifiers {
        var modifiers: KeyModifiers = []
        if control.isOn {
            modifiers.insert(.control)
            control.consume()
        }
        if alt.isOn {
            modifiers.insert(.alt)
            alt.consume()
        }
        return modifiers
    }

    func press(_ key: TerminalKey) {
        let state = view.terminalInputStateSnapshot()
        view.send(
            TerminalKeyEncoder.bytes(
                for: key, modifiers: takeModifiers(), applicationCursor: state?.applicationCursor ?? false,
                disambiguatesEscape: state?.keyboardEnhancementFlags.contains(.disambiguate) ?? false))
    }

    /// A key of the key bar with a character.
    func type(_ text: String) {
        view.insertText(text)
    }

    /// `C` for ^C.
    func pressControl(_ letter: String) {
        control.turnOff()
        view.send(TerminalKeyEncoder.bytes(for: letter, modifiers: .control))
    }

    // MARK: Paste

    /// Text from the pasteboard. It can come from a web page, so it can contain more than the user sees.
    func paste(_ text: String) {
        guard !text.isEmpty else { return }
        guard text.utf8.count <= PendingPaste.maximumBytes else {
            show(TerminalNotice(text: "The text is too large to paste", symbol: "exclamationmark.triangle"))
            return
        }
        let report = PasteInspector.inspect(text)
        if report.needsConfirmation && preferences.confirmsMultilinePaste {
            pendingPaste = PendingPaste(text: text, report: report)
        } else {
            sendPaste(text)
        }
    }

    func confirmPaste(_ paste: PendingPaste) {
        pendingPaste = nil
        if paste.isFromApp { sendFromApp(paste.text) } else { sendPaste(paste.text) }
    }

    private func sendPaste(_ text: String) {
        view.send(PasteEncoder.bytes(for: text, bracketed: isBracketedPasteOn))
    }

    /// Text that the user chose in the app. A line break at the end runs the command.
    ///
    /// Without bracketed paste, the shell runs each complete line at once. For more than one line the user must know that.
    func send(_ text: String) {
        let report = PasteInspector.inspect(text.hasSuffix("\n") ? String(text.dropLast()) : text)
        if report.lineCount > 1, !isBracketedPasteOn {
            pendingPaste = PendingPaste(text: text, report: report, isFromApp: true)
        } else {
            sendFromApp(text)
        }
    }

    private func sendFromApp(_ text: String) {
        view.send(PasteEncoder.bytes(for: text, bracketed: isBracketedPasteOn, runsLastLine: true))
    }

    private var isBracketedPasteOn: Bool {
        view.terminalInputStateSnapshot()?.bracketedPasteMode ?? false
    }

    // MARK: Focus

    func focus() {
        if view.window != nil { _ = view.becomeFirstResponder() }
    }

    func blur() {
        if view.isFirstResponder { _ = view.resignFirstResponder() }
    }

    func focusDidChange(_ isFocused: Bool) {
        if self.isFocused != isFocused { self.isFocused = isFocused }
    }

    // MARK: Appearance

    func setFontSize(_ size: Double) {
        let size = min(max(size.rounded(), Preferences.fontSizes.lowerBound), Preferences.fontSizes.upperBound)
        guard size != preferences.fontSize else { return }
        preferences.fontSize = size
        apply(TerminalAppearance(preferences))
        if preferences.hapticsEnabled { sizeFeedback.selectionChanged() }
    }

    func apply(_ new: TerminalAppearance) {
        let old = appearance
        guard new != old else { return }
        appearance = new
        if new.fontSize != old.fontSize {
            view.font = .monospacedSystemFont(ofSize: new.fontSize, weight: .regular)
        }
        if new.scrollbackLines != old.scrollbackLines { view.changeScrollback(new.scrollbackLines) }
        if new.theme != old.theme { applyTheme() }
        if new.cursorStyle != old.cursorStyle || new.cursorBlinks != old.cursorBlinks { applyCursor() }
    }

    private func applyTheme() {
        view.apply(appearance.theme)
        if view.isFirstResponder { view.reloadInputViews() }
    }

    private func applyCursor() {
        view.applyCursor(appearance.cursorStyle, blinks: appearance.cursorBlinks)
    }

    // MARK: Find

    /// Finds the next or the previous match. Returns for example `(2, 14)`, or nil if there is none.
    func find(_ text: String, forward: Bool) -> (index: Int, total: Int)? {
        guard !text.isEmpty else {
            view.clearSearch()
            return nil
        }
        view.highlightsAllSearchMatches = true
        let found = forward ? view.findNext(text) : view.findPrevious(text)
        guard found else { return nil }
        let summary = view.searchMatchSummary(text)
        return summary.total > 0 ? (summary.index, summary.total) : nil
    }

    func endFind() {
        view.clearSearch()
        view.highlightsAllSearchMatches = false
    }

    // MARK: Notices

    func show(_ notice: TerminalNotice) {
        self.notice = notice
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if self.notice?.id == notice.id { self.notice = nil }
        }
    }

    /// Returns false if the last bell was less than a second ago. A server could ring without end.
    fileprivate func mayRing() -> Bool {
        let now = ContinuousClock.now
        guard now - lastBell > .seconds(1) else { return false }
        lastBell = now
        return true
    }
}

/// What the emulator reports.
extension TerminalController {
    func serverSetClipboard(_ content: [UInt8]) {
        guard preferences.allowsClipboardWrite, content.count <= PendingPaste.maximumBytes,
            // A terminal that the user does not see must not change the pasteboard.
            view.window != nil, UIApplication.shared.applicationState == .active,
            let text = String(validating: content, as: UTF8.self)
        else { return }
        LocalPasteboard.copy(PasteInspector.sanitized(text))
        show(TerminalNotice(text: "The server copied text", symbol: "doc.on.clipboard"))
    }

    func activateLink(_ link: String) {
        if let request = LinkRequest(link) {
            pendingLink = request
        } else {
            show(TerminalNotice(text: "Tern opens only web links", symbol: "link"))
        }
    }

    func bell() {
        guard mayRing(), preferences.hapticsEnabled, view.window != nil else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// Text from the pasteboard that needs a look first.
struct PendingPaste: Identifiable {
    static let maximumBytes = 1024 * 1024

    let id = UUID()
    let text: String
    let report: PasteInspector.Report
    /// A snippet or a start command, and not the pasteboard.
    var isFromApp = false
}

nonisolated struct TerminalNotice: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

/// Sequences that turn off modes which a program did not turn off, because its connection broke.
enum TerminalReset {
    /// Mouse, focus reports and the Kitty keyboard.
    static let afterEnd =
        "\u{1b}[?9l\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1006l\u{1b}[?1004l\u{1b}[<99u\u{1b}[?2026l"

    /// All of these, and: normal cursor keys and keypad, no bracketed paste, visible cursor, automatic line wrap, no
    /// insert mode, no reverse video, the complete scroll region, ASCII letters and plain text. ESC 7 and ESC 8 keep
    /// the cursor in its place, because the scroll region command moves it.
    static let forNewShell =
        afterEnd + "\u{1b}[?1l\u{1b}>\u{1b}[?2004l\u{1b}[?25h\u{1b}[?7h\u{1b}[4l\u{1b}[?5l"
        + "\u{1b}7\u{1b}[r\u{1b}8\u{1b}(B\u{0f}\u{1b}[0m\r\n"
}

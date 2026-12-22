import TernTerm
import UIKit

/// The emulator view with our rules for the pasteboard, the keyboard and the modifiers of the key bar.
final class TernTerminalView: TerminalView {
    weak var controller: TerminalController?

    // The name `init(appearance:)` of UIKit is about something else, so the parameters are explicit.
    init(fontSize: Double, scrollback: Int) {
        // This switch of SwiftTerm prints typed text to the console. An environment variable can turn it on.
        TerminalView.textInputDebugEnabled = false
        super.init(
            frame: .zero,
            font: .monospacedSystemFont(ofSize: fontSize, weight: .regular),
            options: .hardened(scrollback: scrollback)
        )
        // Our key bar is a SwiftUI view, so that it also shows without a keyboard.
        inputAccessoryView = nil
        // SwiftUI gives this view its final frame. A second inset would move the text.
        contentInsetAdjustmentBehavior = .never
        copyOnSelect = .off
        accessibilityIdentifier = "terminal.text"
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwoFingers))
        twoFingerTap.numberOfTouchesRequired = 2
        addGestureRecognizer(twoFingerTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Tern does not use storyboards")
    }

    // MARK: Keyboard traits

    // SwiftTerm already turns off corrections, smart quotes and capitals. Without corrections the keyboard does not
    // learn the words. These are the traits that SwiftTerm does not know.
    @objc var inlinePredictionType: UITextInlinePredictionType = .no
    @objc var mathExpressionCompletionType: UITextMathExpressionCompletionType = .no
    /// Writing Tools can send text to a server.
    @objc var writingToolsBehavior: UIWritingToolsBehavior = .none

    // MARK: Pasteboard

    /// SwiftTerm writes to the pasteboard that iCloud shares with other devices, so we do not call `super`.
    override func copy(_ sender: Any?) {
        if let text = getSelection(), !text.isEmpty { LocalPasteboard.copy(text) }
        clearSelection()
    }

    /// The controller checks the text first. SwiftTerm would send it without a question.
    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        controller?.paste(text)
    }

    @objc private func tappedWithTwoFingers() {
        paste(nil)
    }

    // MARK: Keyboard

    override func insertText(_ text: String) {
        let modifiers = controller?.takeModifiers() ?? []
        guard !modifiers.isEmpty else {
            super.insertText(text)
            return
        }
        if usesKittyKeyboard {
            // The program asked for a different key encoding, which SwiftTerm knows.
            controlModifier = modifiers.contains(.control)
            metaModifier = modifiers.contains(.alt)
            super.insertText(text)
            controlModifier = false
            metaModifier = false
        } else {
            send(TerminalKeyEncoder.bytes(for: text, modifiers: modifiers))
        }
    }

    override func deleteBackward() {
        let modifiers = controller?.takeModifiers() ?? []
        if modifiers.isEmpty {
            super.deleteBackward()
        } else {
            send(TerminalKeyEncoder.bytes(for: .backspace, modifiers: modifiers))
        }
    }

    private var usesKittyKeyboard: Bool {
        terminalInputStateSnapshot()?.keyboardEnhancementFlags.isEmpty == false
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        controller?.focusDidChange(isFirstResponder)
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        controller?.focusDidChange(isFirstResponder)
        return result
    }

    // MARK: Text size

    private var sizeAtStart: Double = 0

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard let controller else { return }
        switch gesture.state {
        case .began:
            sizeAtStart = controller.preferences.fontSize
        case .changed:
            controller.setFontSize(sizeAtStart * gesture.scale)
        default:
            break
        }
    }
}

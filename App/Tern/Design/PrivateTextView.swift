import UIKit

/// A text view for text that can be a secret, for example a configuration file or a private key.
///
/// The normal copy command shares the text with other devices through Universal Clipboard. The normal menu can also
/// send it to other services, for example to translate it or to search the web.
final class PrivateTextView: UITextView {
    override func copy(_ sender: Any?) {
        guard let range = selectedTextRange, let text = text(in: range), !text.isEmpty else { return }
        LocalPasteboard.copy(text)
    }

    override func cut(_ sender: Any?) {
        guard let range = selectedTextRange, let text = text(in: range), !text.isEmpty else { return }
        LocalPasteboard.copy(text)
        // `insertText` and not `replace`, because the delegate must hear about the change.
        insertText("")
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        let permitted: [Selector] = [
            #selector(copy(_:)), #selector(cut(_:)), #selector(paste(_:)), #selector(select(_:)),
            #selector(selectAll(_:)), #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)),
        ]
        return permitted.contains(action) && super.canPerformAction(action, withSender: sender)
    }

    /// Dragging selected text to another app is also a way out.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        textDragInteraction?.isEnabled = false
    }
}

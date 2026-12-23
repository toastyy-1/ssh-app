import SwiftUI
import UIKit

/// A text view for commands, keys and configuration files.
///
/// SwiftUI's `TextEditor` cannot turn off smart quotes and smart dashes. They change `"` to `“` and break commands and
/// files, so this view uses `UITextView`.
struct CodeTextView: UIViewRepresentable {
    @Binding var text: String
    let label: String
    /// If true, the view has the height of its text. If false, it scrolls.
    var growsWithText = false
    /// Increase this number to open the find bar.
    var findRequests = 0

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextView {
        let view = PrivateTextView()
        view.delegate = context.coordinator
        view.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedSystemFont(ofSize: 15, weight: .regular))
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.autocapitalizationType = .none
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.inlinePredictionType = .no
        // The text can be a secret, so system writing features must not process it.
        view.writingToolsBehavior = .none
        view.accessibilityLabel = label
        view.isScrollEnabled = !growsWithText
        if growsWithText {
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        } else {
            view.isFindInteractionEnabled = true
            view.alwaysBounceVertical = true
            view.keyboardDismissMode = .interactive
            view.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.text = $text
        // Compare with the last known value and not with `view.text`, which copies the complete text each time.
        if coordinator.current != text {
            coordinator.current = text
            view.text = text
        }
        if coordinator.findRequests != findRequests {
            coordinator.findRequests = findRequests
            view.findInteraction?.presentFindNavigator(showingReplace: false)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard growsWithText, let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var current = ""
        var findRequests = 0

        init(text: Binding<String>) { self.text = text }

        /// The system adds its own services to the menu. Keep only the standard edit commands.
        func textView(
            _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            let standard = suggestedActions.filter { ($0 as? UIMenu)?.identifier == .standardEdit }
            return UIMenu(children: standard)
        }

        func textViewDidChange(_ textView: UITextView) {
            current = textView.text
            text.wrappedValue = current
        }
    }
}

/// A ``CodeTextView`` for a form row, with a placeholder.
struct CodeField: View {
    @Binding var text: String
    let label: String
    let placeholder: String
    let minimumHeight: CGFloat
    @ScaledMetric(relativeTo: .body) private var placeholderSize: CGFloat = 15

    init(text: Binding<String>, label: String, placeholder: String, minimumHeight: CGFloat = 22) {
        _text = text
        self.label = label
        self.placeholder = placeholder
        self.minimumHeight = minimumHeight
    }

    var body: some View {
        CodeTextView(text: $text, label: label, growsWithText: true)
            .frame(minHeight: minimumHeight, alignment: .topLeading)
            .background(alignment: .topLeading) {
                if text.isEmpty {
                    Text(verbatim: placeholder)
                        .font(.system(size: placeholderSize, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
    }
}

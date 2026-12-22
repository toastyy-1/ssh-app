import Accessibility
import SwiftUI

/// Copies text and confirms it for a moment.
struct CopyButton: View {
    let title: LocalizedStringKey
    let text: String
    @State private var copies = 0
    @State private var showsConfirmation = false

    init(_ title: LocalizedStringKey, text: String) {
        self.title = title
        self.text = text
    }

    var body: some View {
        Button {
            LocalPasteboard.copy(text)
            copies += 1
        } label: {
            Label(
                showsConfirmation ? "Copied" : title,
                systemImage: showsConfirmation ? "checkmark" : "doc.on.doc"
            )
        }
        .task(id: copies) {
            guard copies > 0 else { return }
            showsConfirmation = true
            AccessibilityNotification.Announcement("Copied").post()
            try? await Task.sleep(for: .seconds(2))
            // A new tap cancels this task and starts it again.
            if !Task.isCancelled { showsConfirmation = false }
        }
    }
}

import SwiftUI
import TernCore

/// Shows the text before it goes to the server. Each line can be a command.
struct PastePreviewSheet: View {
    let paste: PendingPaste
    let confirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// Very long text makes SwiftUI slow. The complete text goes to the server, and the sheet says so.
    private static let previewLimit = 5000

    private var text: String { PasteInspector.sanitized(paste.text) }

    var body: some View {
        let text = self.text
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if paste.report.hasControlCharacters {
                        Label(
                            "The text has invisible characters. The preview marks them. Tern removes control characters before it sends the text.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                    }
                    Text(verbatim: PasteInspector.visible(String(text.prefix(Self.previewLimit))))
                        .font(.footnote.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                    if text.count > Self.previewLimit {
                        Text("This is only the start. The complete text has \(text.count) characters.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Paste") {
                        confirm()
                        dismiss()
                    }
                    .accessibilityIdentifier("paste.confirm")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var title: Text {
        paste.report.lineCount > 1 ? Text("Paste \(paste.report.lineCount) Lines?") : Text("Paste This Text?")
    }
}

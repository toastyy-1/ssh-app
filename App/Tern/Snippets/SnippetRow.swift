import SwiftUI
import TernCore

struct SnippetRow: View {
    let snippet: Snippet

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(verbatim: snippet.title)
                if snippet.runsImmediately {
                    Image(systemName: "bolt.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Runs immediately")
                }
            }
            Text(verbatim: snippet.command)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

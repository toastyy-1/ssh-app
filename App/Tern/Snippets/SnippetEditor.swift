import SwiftUI
import TernCore

struct SnippetEditor: View {
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var dismiss
    private let original: Snippet?
    @State private var title: String
    @State private var command: String
    @State private var runsImmediately: Bool
    @State private var asksToDiscard = false
    @State private var error: (any Error)?

    init(snippet: Snippet? = nil) {
        original = snippet
        _title = State(initialValue: snippet?.title ?? "")
        _command = State(initialValue: snippet?.command ?? "")
        _runsImmediately = State(initialValue: snippet?.runsImmediately ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Title", text: $title).autocorrectionDisabled() }
                Section {
                    CodeField(
                        text: $command, label: "Command", placeholder: "tail -f {{file}}", minimumHeight: 90
                    )
                } header: {
                    Text("Command")
                } footer: {
                    Text(verbatim: "Write {{name}} where Tern must ask for a value.")
                }
                if !variables.isEmpty {
                    Section("Tern Asks For") {
                        ForEach(variables, id: \.self) { Text(verbatim: $0) }
                    }
                }
                Section {
                    Toggle("Run Immediately", isOn: $runsImmediately)
                } footer: {
                    Text(
                        runsImmediately
                            ? "Tern sends the command and presses Return."
                            : "Tern types the command. You can change it before you press Return."
                    )
                }
            }
            .navigationTitle(original == nil ? "New Snippet" : "Edit Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(hasChanges)
        .errorAlert($error)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                if hasChanges { asksToDiscard = true } else { dismiss() }
            }
            .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save)
                .disabled(cleanTitle.isEmpty || cleanCommand.isEmpty)
        }
    }

    private var variables: [String] { SnippetTemplate(command).variables }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A line break at the end would run the command, even if "Run Immediately" is off.
    private var cleanCommand: String { command.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasChanges: Bool {
        title != (original?.title ?? "") || command != (original?.command ?? "")
            || runsImmediately != (original?.runsImmediately ?? false)
    }

    private func save() {
        let snippet = Snippet(
            id: original?.id ?? UUID(), title: cleanTitle, command: cleanCommand, runsImmediately: runsImmediately
        )
        do {
            try vault.update { contents in
                if let index = contents.snippets.firstIndex(where: { $0.id == snippet.id }) {
                    contents.snippets[index] = snippet
                } else {
                    contents.snippets.append(snippet)
                }
            }
            dismiss()
        } catch {
            self.error = error
        }
    }
}

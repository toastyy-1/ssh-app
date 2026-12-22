import SwiftUI
import TernCore

/// A small sheet above the terminal. `onInsert` gets the final text and says if Return must follow.
struct SnippetPicker: View {
    let onInsert: (String, Bool) -> Void

    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var path: [Snippet] = []

    init(onInsert: @escaping (String, Bool) -> Void) {
        self.onInsert = onInsert
    }

    private var found: [Snippet] { Snippet.search(query, in: vault.contents.snippets) }

    var body: some View {
        NavigationStack(path: $path) {
            List(found) { snippet in
                Button {
                    select(snippet)
                } label: {
                    SnippetRow(snippet: snippet)
                }
            }
            .overlay {
                if vault.contents.snippets.isEmpty {
                    EmptyState(
                        "No Snippets Yet", symbol: "text.badge.plus",
                        message: "Add commands in the Snippets tab, then send them from here."
                    )
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, prompt: "Search snippets")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle("Snippets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: Snippet.self) { snippet in
                SnippetValuesForm(snippet: snippet) { insert($0, runs: snippet.runsImmediately) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func select(_ snippet: Snippet) {
        let template = SnippetTemplate(snippet.command)
        if template.variables.isEmpty {
            insert(template.filled(with: [:]), runs: snippet.runsImmediately)
        } else {
            path.append(snippet)
        }
    }

    private func insert(_ text: String, runs: Bool) {
        dismiss()
        onInsert(text, runs)
    }
}

/// Asks for the values of a snippet and shows the complete command before it goes to the server.
struct SnippetValuesForm: View {
    let snippet: Snippet
    let onFinish: (String) -> Void
    @State private var values: [String: String] = [:]
    @FocusState private var focus: String?

    private var template: SnippetTemplate { SnippetTemplate(snippet.command) }

    var body: some View {
        let variables = template.variables
        Form {
            Section {
                ForEach(variables, id: \.self) { name in
                    TextField(text: value(for: name), prompt: nil) { Text(verbatim: name) }
                        .keyboardType(.asciiCapable)
                        .focused($focus, equals: name)
                        .submitLabel(name == variables.last ? .done : .next)
                        .onSubmit { focus = nextField(after: name) }
                }
            }
            Section("Command") {
                Text(verbatim: template.filled(with: shownValues))
                    .font(.callout.monospaced())
                    .accessibilityLabel("Complete command")
                    .accessibilityValue(Text(verbatim: template.filled(with: shownValues)))
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle(Text(verbatim: snippet.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(snippet.runsImmediately ? "Run" : "Insert") { onFinish(template.filled(with: values)) }
                    .disabled(!isComplete)
            }
        }
        .onAppear { focus = variables.first }
    }

    private var isComplete: Bool { template.variables.allSatisfy { !(values[$0] ?? "").isEmpty } }

    /// Shows the name of a variable in the preview until it has a value.
    private var shownValues: [String: String] {
        Dictionary(
            uniqueKeysWithValues: template.variables.map { name in
                let value = values[name] ?? ""
                return (name, value.isEmpty ? "‹\(name)›" : value)
            })
    }

    private func value(for name: String) -> Binding<String> {
        Binding {
            values[name] ?? ""
        } set: {
            values[name] = $0
        }
    }

    private func nextField(after name: String) -> String? {
        let names = template.variables
        guard let index = names.firstIndex(of: name), index + 1 < names.count else { return nil }
        return names[index + 1]
    }
}

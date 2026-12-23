import SwiftUI
import TernCore

/// The second tab: saved commands.
struct SnippetList: View {
    private enum Sheet: Identifiable {
        case add
        case edit(Snippet)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let snippet): snippet.id.uuidString
            }
        }
    }

    @Environment(Vault.self) private var vault
    @State private var query = ""
    @State private var sheet: Sheet?
    @State private var error: (any Error)?

    private var found: [Snippet] { Snippet.search(query, in: vault.contents.snippets) }

    var body: some View {
        NavigationStack {
            Group {
                if vault.contents.snippets.isEmpty { starters } else { list }
            }
            .navigationTitle("Snippets")
            .toolbar {
                if vault.contents.snippets.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { EditButton().disabled(!query.isEmpty) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Snippet", systemImage: "plus") { sheet = .add }
                        .accessibilityIdentifier("snippets.add")
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add: SnippetEditor()
            case .edit(let snippet): SnippetEditor(snippet: snippet)
            }
        }
        .errorAlert($error)
    }

    private var starters: some View {
        List {
            Section {
                EmptyState(
                    "No Snippets Yet", symbol: "text.badge.plus",
                    message: "Save the commands that you use often, and send them with one tap."
                )
                .listRowBackground(Color.clear)
            }
            Section("Add an Example") {
                ForEach(Snippet.starters) { snippet in
                    Button {
                        var copy = snippet
                        copy.id = UUID()
                        change { $0.snippets.append(copy) }
                    } label: {
                        SnippetRow(snippet: snippet)
                    }
                }
            }
        }
    }

    private var list: some View {
        List {
            // Not `onDelete` and `onMove` during a search: the positions are not the positions in the complete list.
            ForEach(found) { snippet in
                Button {
                    sheet = .edit(snippet)
                } label: {
                    SnippetRow(snippet: snippet)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(snippet) }
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { sheet = .edit(snippet) }
                    Button("Copy Command", systemImage: "doc.on.doc") { LocalPasteboard.copy(snippet.command) }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(snippet) }
                }
            }
            .onDelete(perform: query.isEmpty ? { offsets in change { $0.snippets.remove(atOffsets: offsets) } } : nil)
            .onMove(
                perform: query.isEmpty
                    ? { source, target in change { $0.snippets.move(fromOffsets: source, toOffset: target) } } : nil
            )
        }
        .overlay {
            if found.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .searchable(text: $query, prompt: "Search snippets")
        .autocorrectionDisabled()
    }

    private func delete(_ snippet: Snippet) {
        change { $0.snippets.removeAll { $0.id == snippet.id } }
    }

    private func change(_ action: (inout VaultContents) -> Void) {
        do {
            try vault.update(action)
        } catch {
            self.error = error
        }
    }
}

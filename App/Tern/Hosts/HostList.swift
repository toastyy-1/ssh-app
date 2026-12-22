import SwiftUI
import TernCore

/// The first tab: all saved servers.
struct HostList: View {
    private enum Sheet: Identifiable {
        case add
        case edit(Host)
        case files(Host)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let host): "edit-\(host.id)"
            case .files(let host): "files-\(host.id)"
            }
        }
    }

    @Environment(Vault.self) private var vault
    @Environment(SessionManager.self) private var sessions
    @Environment(\.credentials) private var credentials
    // The order is not sensitive, and it is only about this screen, so it is not in `Preferences`.
    @AppStorage("hostOrder") private var order = HostOrder.name
    @State private var query = ""
    @State private var sheet: Sheet?
    @State private var hostToDelete: Host?
    @State private var error: (any Error)?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Servers")
                .toolbar { toolbar }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add: HostEditor()
            case .edit(let host): HostEditor(host: host)
            case .files(let host): FileBrowser(host: host)
            }
        }
        .confirmationDialog(
            deleteTitle, isPresented: $hostToDelete.isPresent(), titleVisibility: .visible, presenting: hostToDelete
        ) { host in
            Button("Delete Server", role: .destructive) { change { try $0.delete(host) } }
        } message: { _ in
            Text("Tern also deletes the saved password for this server. Nothing changes on the server.")
        }
        .errorAlert($error)
    }

    @ViewBuilder private var content: some View {
        if vault.contents.hosts.isEmpty {
            EmptyState(
                "No Servers Yet", symbol: "server.rack",
                message: "Add your first server, then connect to it with one tap."
            ) {
                Button("Add Server") { sheet = .add }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
            }
        } else {
            list
        }
    }

    private var list: some View {
        let sections = HostSection.make(from: vault.contents.hosts, matching: query, order: order)
        return List {
            ForEach(sections) { section in
                // One section with all servers needs no header: the title of the screen says the same.
                if sections.count == 1, section.kind == .others {
                    Section { rows(section.hosts) }
                } else {
                    Section(section.title) { rows(section.hosts) }
                }
            }
        }
        .overlay {
            if sections.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .searchable(text: $query, prompt: "Search servers")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private func rows(_ hosts: [Host]) -> some View {
        ForEach(hosts) { host in
            Button {
                sessions.open(host)
            } label: {
                HostRow(host: host, isConnected: sessions.isConnected(host))
            }
            .accessibilityLabel(Text(verbatim: host.displayName))
            .accessibilityValue(Text(verbatim: host.address + (sessions.isConnected(host) ? ", Connected" : "")))
            .accessibilityHint("Connects to the server")
            .accessibilityIdentifier("hosts.row.\(host.displayName)")
            // No full swipe: a server must not start to disappear after one fast gesture.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // This is not a `destructive` button, because that role removes the row before the user confirms.
                Button("Delete", systemImage: "trash") { hostToDelete = host }
                    .tint(.red)
                Button("Edit", systemImage: "pencil") { sheet = .edit(host) }
                    .tint(.gray)
            }
            .contextMenu { menu(for: host) }
        }
    }

    @ViewBuilder private func menu(for host: Host) -> some View {
        Section {
            Button("Connect", systemImage: "terminal") { sessions.open(host) }
            Button("Browse Files", systemImage: "folder") { sheet = .files(host) }
        }
        Section {
            Button("Edit", systemImage: "pencil") { sheet = .edit(host) }
            Button("Duplicate", systemImage: "plus.square.on.square") { change { try $0.duplicate(host) } }
            Button("Copy Address", systemImage: "doc.on.doc") { LocalPasteboard.copy(host.address) }
            Button(
                host.isFavourite ? "Remove from Favourites" : "Add to Favourites",
                systemImage: host.isFavourite ? "star.slash" : "star"
            ) {
                change { try $0.setFavourite(!host.isFavourite, for: host) }
            }
        }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { hostToDelete = host }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if vault.contents.hosts.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $order) {
                        ForEach(HostOrder.allCases) { Label($0.title, systemImage: $0.symbol) }
                    }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add Server", systemImage: "plus") { sheet = .add }
                .accessibilityIdentifier("hosts.add")
        }
    }

    private var deleteTitle: String { "Delete “\(hostToDelete?.displayName ?? "")”?" }

    private func change(_ action: (HostStore) throws -> Void) {
        do {
            try action(HostStore(vault: vault, credentials: credentials))
        } catch {
            self.error = error
        }
    }
}

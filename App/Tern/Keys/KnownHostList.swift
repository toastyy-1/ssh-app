import SwiftUI
import TernCore

/// The servers that the user trusts. To accept a changed key, the user must delete the old one here on purpose.
struct KnownHostList: View {
    @Environment(Vault.self) private var vault
    @State private var query = ""
    @State private var toDelete: KnownHost?
    @State private var error: (any Error)?

    private var hosts: [KnownHost] {
        vault.contents.knownHosts
            .filter { query.isEmpty || $0.endpoint.displayText.localizedStandardContains(query) }
            .sorted {
                ($0.endpoint.displayText, $0.algorithm) < ($1.endpoint.displayText, $1.algorithm)
            }
    }

    var body: some View {
        List {
            Section {
                ForEach(hosts) { row($0) }
            } footer: {
                if !hosts.isEmpty {
                    Text(
                        "Tern compares these fingerprints on each connection. If one changes, Tern blocks the connection."
                    )
                }
            }
        }
        .overlay {
            if vault.contents.knownHosts.isEmpty {
                EmptyState(
                    "No Known Servers", symbol: "checkmark.shield",
                    message: "When you trust a server for the first time, its fingerprint appears here."
                )
            } else if hosts.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Known Servers")
        .confirmationDialog(
            "Forget “\(toDelete?.endpoint.displayText ?? "")”?", isPresented: $toDelete.isPresent(),
            titleVisibility: .visible, presenting: toDelete
        ) { host in
            Button("Forget Server", role: .destructive) { delete(host) }
        } message: { _ in
            Text(
                "Tern asks you to check the fingerprint at the next connection. Do this only if you know why the key of the server changed."
            )
        }
        .errorAlert($error)
    }

    private func row(_ host: KnownHost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: host.endpoint.displayText)
                .font(.headline)
            FingerprintText(host.fingerprint)
            Text(verbatim: "\(host.algorithm) · \(host.addedAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Forget", systemImage: "trash") { toDelete = host }
                .tint(.red)
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ host: KnownHost) {
        do {
            try vault.update { $0.knownHosts.removeAll { $0.id == host.id } }
        } catch {
            self.error = error
        }
    }
}

import SwiftUI
import TernCore

/// All keys. A row shows the start of the fingerprint, so that two keys with similar names are easy to tell apart.
struct KeyList: View {
    @Environment(Vault.self) private var vault
    @State private var createsKey = false

    var body: some View {
        List(vault.contents.keys) { key in
            NavigationLink {
                KeyDetail(key: key)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    KeyRow(key: key, note: KeyUse.summary(count: count(for: key)))
                    Text(verbatim: FingerprintFormat.short(key.fingerprint))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .overlay {
            if vault.contents.keys.isEmpty {
                EmptyState(
                    "No Keys Yet", symbol: "key.horizontal",
                    message: "A key is safer than a password, and you never have to type it."
                ) {
                    Button("Add Key") { createsKey = true }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                }
            }
        }
        .navigationTitle("Keys")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Key", systemImage: "plus") { createsKey = true }
                    .accessibilityIdentifier("keys.add")
            }
        }
        .sheet(isPresented: $createsKey) {
            NavigationStack {
                NewKey()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { createsKey = false }
                        }
                    }
            }
        }
    }

    private func count(for key: KeyRecord) -> Int {
        KeyUse.hosts(using: key, in: vault.contents.hosts).count
    }
}

import SwiftUI
import TernCore

struct KeyDetail: View {
    let key: KeyRecord

    @Environment(Vault.self) private var vault
    @Environment(\.credentials) private var credentials
    @Environment(\.dismiss) private var dismiss
    @State private var asksToDelete = false
    @State private var error: (any Error)?

    private var hosts: [Host] { KeyUse.hosts(using: key, in: vault.contents.hosts) }

    var body: some View {
        Form {
            Section {
                Text(verbatim: key.publicKey)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                CopyButton("Copy Public Key", text: key.publicKey)
                ShareLink(item: key.publicKey) { Label("Share Public Key", systemImage: "square.and.arrow.up") }
                NavigationLink {
                    InstallKeyView(key: key)
                } label: {
                    Label("Install on Server", systemImage: "arrow.right.to.line")
                }
            } header: {
                Text("Public Key")
            } footer: {
                Text("The public key is not a secret. You can give it to any server.")
            }

            Section("Fingerprint") { FingerprintText(key.fingerprint) }

            Section {
                LabeledContent("Type", value: key.kind.title)
                LabeledContent("Created", value: key.createdAt.formatted(date: .abbreviated, time: .omitted))
                if let hardware = key.hardware {
                    LabeledContent("Security Key", value: hardware.productName)
                    LabeledContent("Serial Number", value: hardware.serialNumber)
                } else {
                    LabeledContent("Ask for Face ID", value: key.confirmsEachUse ? "Each Time" : "When Tern Unlocks")
                }
            } footer: {
                if key.kind == .secureEnclaveP256 {
                    Text("The private key is in the Secure Enclave. Nobody can copy it, not even Tern.")
                } else if key.hardware != nil {
                    Text("The private key is on your security key. You need it, and its PIN, for each connection.")
                }
            }

            if !hosts.isEmpty {
                Section("Used By") {
                    ForEach(hosts) { host in
                        Label {
                            Text(verbatim: host.displayName)
                        } icon: {
                            HostSymbol(symbol: host.symbol, tint: host.tint, size: 26)
                        }
                    }
                }
            }

            Section {
                Button("Delete Key", role: .destructive) { asksToDelete = true }
                    .confirmationDialog(
                        "Delete “\(key.name)”?", isPresented: $asksToDelete, titleVisibility: .visible
                    ) {
                        Button("Delete Key", role: .destructive, action: delete)
                    } message: {
                        Text(verbatim: warning)
                    }
            }
        }
        .navigationTitle(Text(verbatim: key.name))
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
    }

    private var warning: String {
        let start =
            key.hardware == nil
            ? "You cannot undo this. Tern has no copy of the private key."
            : "Your security key does not change, and you can add it again."
        switch hosts.count {
        case 0: return start
        case 1: return "\(start) “\(hosts[0].displayName)” uses this key and will ask for a password instead."
        default: return "\(start) \(hosts.count) servers use this key and will ask for a password instead."
        }
    }

    private func delete() {
        do {
            guard let credentials else { throw MessageError("The Keychain is not available.") }
            try credentials.delete(key)
            // No server may point to a key that does not exist.
            try vault.update { contents in
                for index in contents.hosts.indices where contents.hosts[index].authentication == .key(key.id) {
                    contents.hosts[index].authentication = .askEveryTime
                }
            }
            dismiss()
        } catch {
            self.error = error
        }
    }
}

import SwiftUI
import TernCore
import TernSSH

/// How the connection is protected.
struct ConnectionDetails: View {
    let session: TerminalSession

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Address") { Text(verbatim: session.host.address) }
                    LabeledContent("State") { session.state.label }
                    if session.state == .connected, let date = session.connectedAt {
                        LabeledContent("Connected Since") {
                            Text(date, format: .dateTime.day().month().hour().minute())
                        }
                    }
                }
                if let security = session.security { protection(security) }
            }
            .navigationTitle("Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private func protection(_ security: SSHSecurityInfo) -> some View {
        Section {
            if security.isPostQuantum {
                Label {
                    Text("Quantum-safe")
                } icon: {
                    Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
                }
            }
            row("Key Exchange", security.keyExchange)
            row("Cipher", security.cipher)
        } header: {
            Text("Encryption")
        } footer: {
            if security.isPostQuantum {
                Text("Nobody can record this connection now and decrypt it later with a quantum computer.")
            } else {
                Text(
                    """
                    The encryption is strong, but a future quantum computer could read a recording. OpenSSH 9.9 or \
                    later on the server prevents this.
                    """)
            }
        }
        Section("Server Key") {
            row("Type", security.hostKey.algorithm)
            FingerprintText(security.hostKey.fingerprint)
        }
    }

    /// Long algorithm names need their own line.
    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.callout.monospaced())
        }
        .accessibilityElement(children: .combine)
    }
}

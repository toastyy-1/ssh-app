import SwiftUI
import TernCore

/// Explains how a server learns to accept a key.
struct InstallKeyView: View {
    let key: KeyRecord
    /// If this is nil, the screen is part of a navigation stack that already has a way back.
    var onDone: (@MainActor () -> Void)?

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "key.horizontal.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Install the Key on Your Server")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(
                        "The server must know the public key before it accepts “\(key.name)”. You need to do this once. A public key is not a secret."
                    )
                    .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                code(InstallKeyCommand.text(publicKey: key.publicKey))
                CopyButton("Copy Command", text: InstallKeyCommand.text(publicKey: key.publicKey))
            } header: {
                Text("Run This Command on the Server")
            } footer: {
                Text("Sign in with a password or from another computer, paste the command and press Return.")
            }
            Section {
                code(key.publicKey)
                CopyButton("Copy Public Key", text: key.publicKey)
            } header: {
                Text("Or Add the Public Key Yourself")
            } footer: {
                Text("Hosting providers often have a page for SSH keys.")
            }
        }
        .navigationTitle("Install Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
    }

    private func code(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote.monospaced())
            .foregroundStyle(.secondary)
    }
}

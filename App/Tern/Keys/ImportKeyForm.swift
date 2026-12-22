import SwiftUI
import TernCore
import TernKeys
import UIKit
import UniformTypeIdentifiers

struct ImportKeyForm: View {
    @Binding var method: NewKey.Method
    let onCreated: (KeyRecord) -> Void

    @Environment(Vault.self) private var vault
    @Environment(\.credentials) private var credentials
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    /// False if the text came from a file. Then the key is not on the clipboard.
    @State private var mayBeOnClipboard = true
    @State private var needsPassphrase = false
    @State private var passphrase = ""
    @State private var name = ""
    @State private var confirmsEachUse = false
    @State private var selectsFile = false
    @State private var isWorking = false
    @State private var problem: String?
    @State private var imported: KeyRecord?
    @State private var asksAboutClipboard = false
    @State private var error: (any Error)?

    var body: some View {
        Form {
            KeyMethodSection(method: $method)
            Section {
                CodeField(
                    text: $text, label: "Private key", placeholder: "-----BEGIN OPENSSH PRIVATE KEY-----",
                    minimumHeight: 110
                )
                .frame(maxHeight: 220, alignment: .top)
                .clipped()
                .privacySensitive()
                Button("Choose a File", systemImage: "folder") { selectsFile = true }
            } header: {
                Text("Private Key")
            } footer: {
                if let problem {
                    ProblemText(problem)
                } else {
                    Text("Paste the private key or choose its file. Tern supports Ed25519 and ECDSA keys.")
                }
            }
            if needsPassphrase {
                Section {
                    SecureField("Passphrase", text: $passphrase)
                        .textContentType(.oneTimeCode)
                        .onSubmit(startImport)
                } footer: {
                    Text("Tern uses the passphrase once and does not store it.")
                }
            }
            KeyOptionsSection(name: $name, confirmsEachUse: $confirmsEachUse)
            Section {
                Button(action: startImport) {
                    HStack {
                        Text("Import Key")
                        if isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!canImport)
            }
        }
        .onAppear {
            if name.isEmpty {
                name = KeyUse.suggestedName(existing: vault.contents.keys.map(\.name), base: "Imported Key")
            }
        }
        .onDisappear(perform: clearSecrets)
        .onChange(of: vault.state) { _, state in
            // The form stays open behind the lock screen, but a secret must not stay in memory.
            if state != .unlocked { clearSecrets() }
        }
        .onChange(of: text) {
            problem = nil
            needsPassphrase = false
        }
        .fileImporter(
            isPresented: $selectsFile, allowedContentTypes: [.data], allowsMultipleSelection: false,
            onCompletion: readFile
        )
        .alert("Clear the Clipboard?", isPresented: $asksAboutClipboard) {
            Button("Clear Clipboard", role: .destructive) {
                UIPasteboard.general.items = []
                finish()
            }
            Button("Keep", role: .cancel, action: finish)
        } message: {
            Text(
                "The key is in Tern now. If you copied the private key, other apps can still read it from the clipboard."
            )
        }
        .errorAlert($error)
    }

    private var canImport: Bool {
        !isWorking && !text.isEmpty && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (!needsPassphrase || !passphrase.isEmpty)
    }

    private func readFile(_ result: Result<[URL], any Error>) {
        do {
            guard let url = try result.get().first else { return }
            text = try KeyFileReader.text(at: url)
            mayBeOnClipboard = false
            name = url.deletingPathExtension().lastPathComponent
        } catch let error as KeyImportError {
            problem = ErrorText.message(for: error)
        } catch {
            self.error = error
        }
    }

    private func startImport() {
        guard canImport else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            await importKey()
        }
    }

    private func importKey() async {
        do {
            guard let credentials else { throw MessageError("The Keychain is not available.") }
            let key = try await KeyFileReader.key(from: text, passphrase: needsPassphrase ? passphrase : nil)
            if let existing = vault.contents.keys.first(where: { $0.publicKey == key.publicKeyLine }) {
                problem = "This key is already in Tern with the name “\(existing.name)”."
                return
            }
            let record = try await credentials.add(
                key, name: name.trimmingCharacters(in: .whitespaces), confirmsEachUse: confirmsEachUse
            )
            clearSecrets()
            imported = record
            if mayBeOnClipboard { asksAboutClipboard = true } else { finish() }
        } catch KeyImportError.passphraseRequired {
            needsPassphrase = true
        } catch let error as KeyImportError {
            problem = ErrorText.message(for: error)
        } catch {
            self.error = error
        }
    }

    private func finish() {
        guard let record = imported else { return }
        onCreated(record)
        dismiss()
    }

    private func clearSecrets() {
        text = ""
        passphrase = ""
        needsPassphrase = false
    }
}

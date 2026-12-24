import SwiftUI
import TernCore

/// Adds a key that is on a YubiKey, a Ledger or another OpenPGP card. Tern reads only the public part.
struct HardwareKeyForm: View {
    @Binding var method: NewKey.Method
    let onCreated: (KeyRecord) -> Void

    @Environment(Vault.self) private var vault
    @Environment(\.credentials) private var credentials
    @Environment(\.hardwareKeys) private var reader
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var active: CardConnection?
    @State private var work: Task<Void, Never>?
    @State private var error: (any Error)?

    var body: some View {
        Form {
            KeyMethodSection(method: $method)
            Section {
                TextField("Name (optional)", text: $name)
                    .autocorrectionDisabled()  // iOS can sync learned words through iCloud.
            } footer: {
                Text(
                    "Use the authentication key of the OpenPGP application on a YubiKey, a Ledger or another card. It must be an Ed25519 or ECDSA key. The private key never leaves the device."
                )
            }
            HardwareKeySection(
                canUseNFC: reader?.canUseNFC == true, active: active, cableHint: "Reading the key…", error: error,
                start: start)
            Section {
            } footer: {
                Text("A Ledger works only with a cable. Open its OpenPGP app first.")
            }
        }
        .onDisappear { work?.cancel() }
    }

    private func start(_ connection: CardConnection) {
        guard active == nil else { return }
        error = nil
        active = connection
        work = Task {
            defer { active = nil }
            do {
                guard let reader, let credentials else { throw MessageError("The Keychain is not available.") }
                let found = try await reader.readKey(over: connection)
                try Task.checkCancellation()
                let typed = name.trimmingCharacters(in: .whitespaces)
                let suggestion = KeyUse.suggestedName(
                    existing: vault.contents.keys.map(\.name), base: found.hardware.productName)
                onCreated(try credentials.add(found, name: typed.isEmpty ? suggestion : typed))
                dismiss()
            } catch {
                self.error = error
            }
        }
    }
}

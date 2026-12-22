import SwiftUI
import TernCore

/// The part of the editor that selects a key or a password.
struct HostSignInSection: View {
    @Binding var draft: HostDraft
    @Environment(Vault.self) private var vault

    var body: some View {
        Section {
            Picker("Sign in with", selection: $draft.signIn) {
                ForEach(HostDraft.SignIn.allCases) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            switch draft.signIn {
            case .key: keyRows
            case .password: passwordRows
            }
        } header: {
            Text("Sign In With")
        } footer: {
            footer
        }
    }

    @ViewBuilder private var keyRows: some View {
        ForEach(vault.contents.keys) { key in
            Button {
                draft.keyID = key.id
            } label: {
                HStack {
                    KeyRow(key: key)
                    Spacer()
                    if draft.keyID == key.id {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                }
                .foregroundStyle(Color.primary)
                .contentShape(.rect)
            }
            .accessibilityAddTraits(draft.keyID == key.id ? .isSelected : [])
        }
        NavigationLink {
            NewKey { draft.keyID = $0.id }
        } label: {
            Label("Create a New Key", systemImage: "plus")
        }
        // The user can copy the public key again for a server that is already saved.
        if let key = selectedKey, draft.original?.authentication == .key(key.id) {
            NavigationLink("Install Key on Server") { InstallKeyView(key: key) }
        }
    }

    @ViewBuilder private var passwordRows: some View {
        Picker("Password", selection: $draft.savesPassword) {
            Text("Ask Every Time").tag(false)
            Text("Save in Keychain").tag(true)
        }
        if draft.savesPassword {
            SecureField(
                draft.keepsSavedPassword ? "Saved. Type to replace it." : "Enter the password", text: $draft.password
            )
            // Without this, iOS offers to save the password in iCloud Keychain.
            .textContentType(.oneTimeCode)
            .accessibilityLabel("Password")
        }
    }

    @ViewBuilder private var footer: some View {
        if draft.needsKey {
            Text("Select a key or create a new one.")
        } else if draft.signIn == .password, draft.savesPassword {
            if draft.original?.authentication == .savedPassword, draft.changesAccount, draft.password.isEmpty {
                Text("The address or the user changed, so Tern removes the saved password. Type it again to keep it.")
            } else {
                Text("The password stays on this iPhone, behind Face ID or your passcode.")
            }
        }
    }

    private var selectedKey: KeyRecord? {
        vault.contents.keys.first { $0.id == draft.keyID }
    }
}

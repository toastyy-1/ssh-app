import SwiftUI

/// Deletes everything after two questions.
struct EraseSection: View {
    @Environment(Vault.self) private var vault
    @Environment(Preferences.self) private var preferences
    @Environment(SessionManager.self) private var sessions
    @State private var asksFirst = false
    @State private var asksAgain = false
    @State private var error: (any Error)?

    var body: some View {
        Section {
            Button("Erase All Data", role: .destructive) { asksFirst = true }
                .confirmationDialog("Erase all data in Tern?", isPresented: $asksFirst, titleVisibility: .visible) {
                    Button("Continue", role: .destructive) { asksAgain = true }
                } message: {
                    Text("This deletes all servers, keys, passwords, snippets, downloads and settings on this iPhone.")
                }
                .alert("Are you sure?", isPresented: $asksAgain) {
                    Button("Erase Everything", role: .destructive, action: erase)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("There is no copy. If a key is your only way to enter a server, you lose access to it.")
                }
                .errorAlert($error)
        } footer: {
            Text("Nothing changes on your servers.")
        }
    }

    private func erase() {
        // First stop everything that could write a file or use a key.
        sessions.closeAll()
        TransferCenter.shared.removeAll()
        do {
            try vault.eraseEverything()
        } catch {
            self.error = error
        }
        // The vault removed the stored values, but the values in memory are still the old ones.
        preferences.reset()
    }
}

import SwiftUI

/// Explains why the data is not available and what the user can do.
struct VaultProblemView: View {
    let problem: Vault.VaultProblem
    let lock: AppLock

    @State private var asksToErase = false
    @State private var eraseMessage: String?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(explanation)
            if let eraseMessage { Text(eraseMessage).foregroundStyle(.red) }
        } actions: {
            switch problem {
            case .damaged, .keyMissing:
                Button("Erase and Start Again", role: .destructive) { asksToErase = true }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                    .controlSize(.large)
                    .accessibilityIdentifier("erase-button")
            case .storage:
                Button("Try Again") { lock.unlock() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(lock.isUnlocking)
                    .accessibilityIdentifier("retry-button")
            case .noPasscode, .newerVersion:
                EmptyView()
            }
        }
        .fillsScreen()
        .accessibilityIdentifier("vault-problem")
        .alert("Erase everything in Tern?", isPresented: $asksToErase) {
            Button("Erase", role: .destructive, action: erase)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This removes all servers, keys, passwords, snippets and downloaded files from this iPhone. "
                    + "You cannot undo it."
            )
        }
    }

    private func erase() {
        do {
            try lock.vault.eraseEverything()
        } catch {
            eraseMessage = error.localizedDescription
        }
    }

    private var title: String {
        switch problem {
        case .noPasscode: "Set a Passcode"
        case .damaged: "Your Data Is Damaged"
        case .keyMissing: "Your Data Cannot Be Opened"
        case .newerVersion: "Update Tern"
        case .storage: "Your Data Is Not Available"
        }
    }

    private var symbol: String {
        switch problem {
        case .noPasscode: "lock.slash"
        case .damaged: "exclamationmark.triangle"
        case .keyMissing: "key"
        case .newerVersion: "arrow.down.circle"
        case .storage: "externaldrive.badge.exclamationmark"
        }
    }

    private var explanation: String {
        switch problem {
        case .noPasscode:
            "Tern encrypts your servers and keys with the passcode of your iPhone. "
                + "Open Settings, tap Face ID & Passcode, and turn on the passcode. Then come back here."
        case .damaged:
            "The encrypted file on this iPhone was changed or is not complete. Tern did not change it. "
                + "Close Tern and open it again. If you see this message again, you must start with an empty Tern."
        case .keyMissing:
            "The encryption key is not on this iPhone. This happens if you turn off the passcode, or if you move "
                + "your data to a new iPhone. For your security, nobody can restore the key."
        case .newerVersion:
            "A newer version of Tern saved your data. Install the newest version to open it. Your data is safe."
        case .storage(let detail):
            "Tern could not read the encrypted file or its key. Your data was not changed. (\(detail))"
        }
    }
}

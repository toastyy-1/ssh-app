import SwiftUI

/// Shown while the vault is locked. ``AppLock`` starts Face ID automatically once; after a cancel the button starts it.
struct LockScreen: View {
    let lock: AppLock

    var body: some View {
        ContentUnavailableView {
            Label("Tern is locked", systemImage: "bird.fill")
        } description: {
            if let message = lock.unlockMessage { Text(message) }
        } actions: {
            Button {
                lock.unlock()
            } label: {
                Text("Unlock").frame(minWidth: 160)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(lock.isUnlocking)
            .accessibilityHint("Uses Face ID or your passcode")
            .accessibilityIdentifier("unlock-button")
        }
        .fillsScreen()
        .accessibilityIdentifier("lock-screen")
    }
}

import SwiftUI

/// Owns the long-lived objects of the app and connects them. There is one instance for the life of the process.
final class AppModel {
    let preferences: Preferences
    let vault: Vault
    let credentials: CredentialStore
    let hardwareKeys: HardwareKeyReader
    let lock: AppLock
    let sessions: SessionManager
    let updates: UpdateChecker

    init() {
        LocalData.eraseIfUITestAsks()  // Must be first: the objects below read what it erases.
        LocalFiles.removeTemporaryFiles()
        LocalPasteboard.protectSystemCopies()
        preferences = Preferences()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uitest-dark") { preferences.appearance = .dark }
        #endif
        vault = Vault()
        credentials = CredentialStore(vault: vault)
        hardwareKeys = HardwareKeyReader(prompts: vault.prompts)
        lock = AppLock(vault: vault, preferences: preferences)
        sessions = SessionManager(
            vault: vault, credentials: credentials, hardwareKeys: hardwareKeys, preferences: preferences)
        updates = UpdateChecker(preferences: preferences)
    }

    func sceneBecameActive() {
        lock.sceneBecameActive()  // First: it can lock the vault, and then the sessions must wait.
        sessions.appBecameActive()
        Task { await updates.checkAutomaticallyIfNeeded() }
    }

    func sceneEnteredBackground() {
        lock.sceneEnteredBackground()
        sessions.appEnteredBackground()
    }
}

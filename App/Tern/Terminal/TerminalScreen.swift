import SwiftUI
import UIKit

/// The active terminal at full screen. The root view shows it while `SessionManager.isTerminalPresented` is true.
struct TerminalScreen: View {
    @Environment(SessionManager.self) private var sessions
    @Environment(Preferences.self) private var preferences
    @State private var showsSwitcher = false

    var body: some View {
        let theme = TerminalTheme.named(preferences.themeID)
        ZStack {
            // Also the picture for the short time after the last session closed.
            theme.backgroundColor.ignoresSafeArea()
            if let session = sessions.active {
                SessionScreen(session: session) { showsSwitcher = true }
                    .id(session.id)
            }
        }
        // The glass and the text on it must match the terminal and not the system setting.
        .preferredColorScheme(theme.colorScheme)
        // The switcher can change the active session, so it cannot belong to the screen of one session.
        .sheet(isPresented: $showsSwitcher, onDismiss: focus) { SessionSwitcher() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.screen")
        .onAppear(perform: updateIdleTimer)
        .onChange(of: preferences.keepsScreenOn) { updateIdleTimer() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func focus() {
        guard let session = sessions.active, session.state == .connected else { return }
        session.terminal.focus()
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = preferences.keepsScreenOn
    }
}

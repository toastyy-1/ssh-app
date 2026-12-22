import SwiftUI

/// Selects what is behind the cover window: the welcome page or the app.
///
/// `AppLock` shows the lock screen, the privacy cover and vault problems in a separate window, because they must also
/// cover sheets and the terminal. So this view shows nothing for these states.
struct RootView: View {
    @Environment(Vault.self) private var vault
    @Environment(SessionManager.self) private var sessions
    /// The tabs stay in place behind the lock, so that a lock does not close the terminal or lose the position.
    @State private var showsTabs = false

    var body: some View {
        content
            .onChange(of: vault.state, initial: true) { _, state in
                if state != .unlocked { LocalFiles.removePreviews() }
                switch state {
                case .unlocked: showsTabs = true
                case .locked: break
                case .empty, .unavailable:
                    // Also after "Erase all data": nothing of the old data may stay open.
                    sessions.closeAll()
                    sessions.isTerminalPresented = false
                    showsTabs = false
                }
            }
    }

    @ViewBuilder private var content: some View {
        if vault.state == .empty {
            WelcomeView { try? await vault.create() }
        } else if showsTabs {
            MainTabs()
        } else {
            PrivacyCover()
        }
    }
}

private struct MainTabs: View {
    private enum Page: Hashable { case servers, snippets, settings }

    @Environment(SessionManager.self) private var sessions
    @State private var page = Page.servers

    var body: some View {
        @Bindable var sessions = sessions
        tabs
            .tabBarMinimizeBehavior(.onScrollDown)
            .fullScreenCover(isPresented: $sessions.isTerminalPresented) {
                TerminalScreen()
            }
    }

    @ViewBuilder private var tabs: some View {
        // The accessory takes space even when its content is empty, so it exists only while there is a session.
        if sessions.sessions.isEmpty {
            tabView
        } else {
            tabView.tabViewBottomAccessory { SessionBar() }
        }
    }

    private var tabView: some View {
        TabView(selection: $page) {
            Tab("Servers", systemImage: "server.rack", value: .servers) { HostList() }
                .accessibilityIdentifier("tab.servers")
            Tab("Snippets", systemImage: "text.quote", value: .snippets) { SnippetList() }
                .accessibilityIdentifier("tab.snippets")
            Tab("Settings", systemImage: "gear", value: .settings) { SettingsRoot() }
                .accessibilityIdentifier("tab.settings")
        }
    }
}

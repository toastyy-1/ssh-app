import SwiftUI
import TernCore

/// One terminal with its header, key bar and messages.
struct SessionScreen: View {
    let session: TerminalSession
    let showSwitcher: () -> Void

    enum Sheet: String, Identifiable {
        case files, snippets, details
        var id: Self { self }
    }

    @Environment(SessionManager.self) private var sessions
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: Sheet?
    @State private var isFinding = false

    private var terminal: TerminalController { session.terminal }

    var body: some View {
        @Bindable var terminal = session.terminal
        TerminalViewport(controller: terminal)
            .padding(.horizontal, 6)
            .overlay { if session.state == .connecting { ConnectingView(session: session) } }
            .overlay(alignment: .top) { messages }
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .animation(reduceMotion ? nil : .snappy, value: session.state)
            .animation(reduceMotion ? nil : .snappy, value: terminal.notice)
            .onChange(of: TerminalAppearance(preferences), initial: true) { _, new in terminal.apply(new) }
            .onChange(of: session.state, initial: true) { _, state in
                if state == .connected { terminal.focus() }
            }
            .sheet(item: $sheet, onDismiss: focusIfConnected, content: content)
            .sheet(item: $terminal.pendingPaste, onDismiss: focusIfConnected) { paste in
                PastePreviewSheet(paste: paste) { terminal.confirmPaste(paste) }
            }
            .sheet(item: $terminal.pendingLink, onDismiss: focusIfConnected) { LinkSheet(request: $0) }
    }

    // MARK: Parts

    private var header: some View {
        VStack(spacing: 6) {
            TerminalHeader(
                session: session,
                sheet: $sheet,
                showSwitcher: showSwitcher,
                find: { isFinding = true },
                dismiss: { sessions.isTerminalPresented = false }
            )
            if isFinding {
                FindBar(controller: terminal) {
                    isFinding = false
                    focusIfConnected()
                }
            }
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder private var footer: some View {
        switch session.state {
        case .ended(let reason):
            EndedCard(reason: reason, reconnect: session.reconnect) { sessions.close(session) }
        case .connecting:
            EmptyView()
        case .connected, .reconnecting:
            if !HardwareKeyboard.shared.isConnected {
                KeyBar(controller: terminal) { sheet = .snippets }
            }
        }
    }

    @ViewBuilder private var messages: some View {
        VStack(spacing: 8) {
            if case .reconnecting = session.state { ReconnectingBanner(session: session) }
            if let notice = terminal.notice { NoticeLabel(notice: notice) }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func content(_ sheet: Sheet) -> some View {
        switch sheet {
        case .files: FileBrowser(host: session.host)
        case .snippets:
            SnippetPicker { text, runs in session.send(runs ? text + "\n" : text) }
        case .details: ConnectionDetails(session: session)
        }
    }

    private func focusIfConnected() {
        if session.state == .connected { terminal.focus() }
    }
}

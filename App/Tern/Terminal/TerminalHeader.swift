import SwiftUI

/// Three small glass controls: back, the server name and a menu. A swipe down also goes back.
struct TerminalHeader: View {
    let session: TerminalSession
    @Binding var sheet: SessionScreen.Sheet?
    let showSwitcher: () -> Void
    let find: () -> Void
    let dismiss: () -> Void

    @Environment(SessionManager.self) private var sessions
    @Environment(Preferences.self) private var preferences
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// In landscape each line of text is important.
    private var size: CGFloat { verticalSizeClass == .compact ? 36 : 44 }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: dismiss) { circle("chevron.down") }
                    .accessibilityLabel("Back to servers")
                    .accessibilityIdentifier("terminal.dismiss")
                Spacer(minLength: 0)
                title
                Spacer(minLength: 0)
                menu
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .gesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                if value.translation.height > 48, abs(value.translation.width) < value.translation.height { dismiss() }
            }
        )
    }

    private func circle(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .frame(width: size, height: size)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }

    private var title: some View {
        Button(action: showSwitcher) {
            HStack(spacing: 8) {
                StatusDot(state: session.state)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: session.host.displayName)
                        .font(.subheadline.weight(.semibold))
                    if verticalSizeClass != .compact, !session.title.isEmpty {
                        Text(verbatim: session.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                if sessions.sessions.count > 1 {
                    Text(verbatim: "\(sessions.sessions.count)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: .capsule)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: size)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .accessibilityLabel(Text(verbatim: session.host.displayName))
        .accessibilityValue(session.state.label)
        .accessibilityHint("Shows all terminals")
        .accessibilityIdentifier("terminal.title")
    }

    private var menu: some View {
        Menu {
            Section {
                Button("New Terminal Here", systemImage: "plus.rectangle.on.rectangle") { sessions.duplicate(session) }
                Button("Files", systemImage: "folder") { sheet = .files }
                Button("Snippets", systemImage: "text.badge.plus") { sheet = .snippets }
                    .disabled(session.state != .connected)
                Button("Find", systemImage: "magnifyingglass", action: find)
            }
            Section {
                Menu("Text Size", systemImage: "textformat.size") {
                    Button("Larger", systemImage: "plus") { changeSize(1) }
                    Button("Smaller", systemImage: "minus") { changeSize(-1) }
                    Button("Default", systemImage: "arrow.counterclockwise") {
                        session.terminal.setFontSize(Preferences.defaultFontSize)
                    }
                }
                Button("Connection Details", systemImage: "lock.shield") { sheet = .details }
            }
            Section {
                Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { sessions.close(session) }
            }
        } label: {
            circle("ellipsis")
        }
        .accessibilityLabel("Terminal menu")
        .accessibilityIdentifier("terminal.menu")
    }

    private func changeSize(_ step: Double) {
        session.terminal.setFontSize(preferences.fontSize + step)
    }
}

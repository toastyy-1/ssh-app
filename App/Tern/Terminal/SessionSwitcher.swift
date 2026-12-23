import SwiftUI

/// All open terminals as cards.
struct SessionSwitcher: View {
    @Environment(SessionManager.self) private var sessions
    @Environment(Preferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(sessions.sessions) { session in
                        SessionCard(
                            session: session,
                            isActive: session.id == sessions.active?.id,
                            open: {
                                sessions.active = session
                                dismiss()
                            },
                            close: { withAnimation(reduceMotion ? nil : .snappy) { sessions.close(session) } }
                        )
                        .transition(.opacity)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Terminals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("switcher.close")
                }
                ToolbarItem(placement: .primaryAction) {
                    // The server list is under the terminal.
                    Button("New Session", systemImage: "plus") { sessions.isTerminalPresented = false }
                        .accessibilityIdentifier("switcher.new")
                }
            }
        }
        // Without this, the sheet takes its tint from the colours of the terminal behind it.
        .presentationBackground(TerminalTheme.named(preferences.themeID).backgroundColor)
    }
}

private struct SessionCard: View {
    let session: TerminalSession
    let isActive: Bool
    let open: () -> Void
    let close: () -> Void

    @Environment(Preferences.self) private var preferences
    @State private var picture: UIImage?
    @State private var offset: CGFloat = 0

    private static let closeDistance: CGFloat = 90

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) { preview }
                .buttonStyle(.plain)
                .overlay(alignment: .topTrailing) { closeButton }
            HStack(spacing: 8) {
                StatusDot(state: session.state)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: session.host.displayName).font(.subheadline.weight(.semibold))
                    Group {
                        if session.title.isEmpty { session.state.label } else { Text(verbatim: session.title) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .offset(x: offset)
        .opacity(1 - min(abs(offset) / 240, 0.7))
        .simultaneousGesture(swipe)
        .task { picture = TerminalThumbnail.image(of: session.terminal, theme: .named(preferences.themeID)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: session.host.displayName))
        .accessibilityValue(session.state.label)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "Close", close)
        .accessibilityIdentifier("switcher.card")
    }

    private var preview: some View {
        TerminalTheme.named(preferences.themeID).backgroundColor
            .aspectRatio(0.8, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if let picture {
                    Image(uiImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(minWidth: 0, minHeight: 0, alignment: .topLeading)
                }
            }
            .clipShape(.rect(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(
                        isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isActive ? 3 : 1)
            }
            .contentShape(.rect(cornerRadius: 20))
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .frame(width: 28, height: 28)
                .glassEffect(.regular.interactive(), in: .circle)
                // The visible circle is small, but the target is 44 pt.
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Only a horizontal swipe to the left. The list keeps the vertical movement.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                let isHorizontal = abs(value.translation.width) > abs(value.translation.height)
                offset = isHorizontal ? min(value.translation.width, 0) : 0
            }
            .onEnded { _ in
                if offset < -Self.closeDistance {
                    close()
                } else {
                    withAnimation(.snappy) { offset = 0 }
                }
            }
    }
}

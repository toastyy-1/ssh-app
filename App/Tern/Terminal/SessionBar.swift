import SwiftUI

/// The small bar above the tab bar while a session is open, for `tabViewBottomAccessory`. A tap opens the terminal.
struct SessionBar: View {
    @Environment(SessionManager.self) private var sessions
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let session = sessions.active ?? sessions.sessions.last {
            Button {
                sessions.active = session
                sessions.isTerminalPresented = true
            } label: {
                HStack(spacing: 10) {
                    StatusDot(state: session.state)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: session.host.displayName)
                            .font(.subheadline.weight(.semibold))
                        if placement != .inline {
                            session.state.label
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if sessions.sessions.count > 1 {
                        Text("\(sessions.sessions.count) terminals")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.up")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the terminal")
            .accessibilityIdentifier("session.bar")
        }
    }
}

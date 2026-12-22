import SwiftUI

extension TerminalSession.State {
    var label: Text {
        switch self {
        case .connecting: Text("Connecting")
        case .connected: Text("Connected")
        case .reconnecting: Text("Reconnecting")
        case .ended(let reason): Text(verbatim: reason.title)
        }
    }
}

/// The state as a small mark. The shape changes too, because some people cannot see the difference between the colours.
struct StatusDot: View {
    let state: TerminalSession.State
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 8

    var body: some View {
        Group {
            switch state {
            case .connected: Circle().fill(.green)
            case .connecting, .reconnecting: Circle().strokeBorder(.orange, lineWidth: 2)
            case .ended(let reason):
                Capsule().fill(reason.isProblem ? Color.red : Color.gray).frame(height: size / 3)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Quiet progress for the first connection.
struct ConnectingView: View {
    let session: TerminalSession

    var body: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            VStack(spacing: 4) {
                Text("Connecting").font(.headline)
                Text(verbatim: session.host.address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            Button("Cancel", role: .cancel) { session.cancelConnecting() }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("terminal.cancel")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }
}

/// A slim line on top. The old text stays readable.
struct ReconnectingBanner: View {
    let session: TerminalSession

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Reconnecting…").font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            Button("Stop") { session.cancelConnecting() }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 360)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// The reason why the session ended and what the user can do.
struct EndedCard: View {
    let reason: EndReason
    let reconnect: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: reason.symbol)
                    .font(.title3)
                    .foregroundStyle(reason.isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: reason.title).font(.headline)
                    Text(verbatim: reason.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                Button(action: close) { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("terminal.close")
                Button(action: reconnect) { Text("Reconnect").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("terminal.reconnect")
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(maxWidth: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct NoticeLabel: View {
    let notice: TerminalNotice

    var body: some View {
        Label { Text(verbatim: notice.text) } icon: { Image(systemName: notice.symbol) }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
            .transition(.opacity)
            .onAppear { AccessibilityNotification.Announcement(notice.text).post() }
    }
}

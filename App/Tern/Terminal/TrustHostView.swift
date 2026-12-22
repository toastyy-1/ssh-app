import SwiftUI
import TernCore
import TernSSH

/// The first connection to a server.
struct TrustHostView: View {
    let host: Host
    let key: PresentedHostKey
    let answer: @MainActor (SessionQuestion.Answer?) -> Void

    /// The usual path of the key with this algorithm.
    private var command: String {
        let type = key.algorithm.hasPrefix("ecdsa") ? "ecdsa" : "ed25519"
        return "ssh-keygen -lf /etc/ssh/ssh_host_\(type)_key.pub"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                QuestionHeader(symbol: "checkmark.shield", title: "Is this your server?", host: host)
                Text(
                    """
                    This is the first connection. Compare this fingerprint with the one from your server. If it is \
                    different, somebody could be between you and the server.
                    """)
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: key.algorithm).font(.caption).foregroundStyle(.secondary)
                    FingerprintText(key.fingerprint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
                DisclosureGroup("How to check") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Run this command on the server, for example in the console of your hosting provider:")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(verbatim: command)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                        CopyButton("Copy Command", text: command)
                            .font(.subheadline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
            }
            .padding(20)
        }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 8) {
                WideButton(title: "Trust and Connect") { answer(.trust) }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("question.trust")
                WideButton(title: "Cancel", role: .cancel) { answer(nil) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("question.cancel")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }
}

/// The server shows a different key than before. This page has no way to continue.
struct HostKeyChangedView: View {
    let host: Host
    let key: PresentedHostKey
    let trusted: [KnownHost]
    let answer: @MainActor (SessionQuestion.Answer?) -> Void

    @Environment(Preferences.self) private var preferences
    @State private var didAppear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                QuestionHeader(
                    symbol: "exclamationmark.shield.fill", title: "The server's identity changed", host: host,
                    color: .red)
                Text(
                    """
                    Somebody could be trying to read your connection. It is also possible that the server was \
                    reinstalled. Tern stopped before it sent a password or a key.
                    """)
                fingerprint("The server shows now", key.algorithm, key.fingerprint, color: .red)
                ForEach(trusted) { old in
                    fingerprint("You trusted before", old.algorithm, old.fingerprint, color: .secondary)
                }
                Text(
                    """
                    Ask the administrator of the server. If the change is correct, remove the old key in Settings > \
                    Known Hosts, and connect again.
                    """)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .safeAreaBar(edge: .bottom) {
            WideButton(title: "Stop") { answer(nil) }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .accessibilityIdentifier("question.stop")
        }
        .onAppear { didAppear = true }
        .sensoryFeedback(.error, trigger: didAppear) { _, _ in preferences.hapticsEnabled }
    }

    private func fingerprint(
        _ title: LocalizedStringKey, _ algorithm: String, _ fingerprint: String, color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            Text(verbatim: algorithm).font(.caption).foregroundStyle(.secondary)
            FingerprintText(fingerprint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
    }
}

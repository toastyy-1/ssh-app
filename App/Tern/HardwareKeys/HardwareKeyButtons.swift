import SwiftUI

/// "Use NFC" and "Use Cable", with the progress and the last problem.
struct HardwareKeySection: View {
    var canUseNFC: Bool
    var isEnabled = true
    /// The connection that works at this moment.
    let active: CardConnection?
    /// What the user must do now with a key on the cable.
    let cableHint: LocalizedStringKey
    let error: (any Error)?
    let start: (CardConnection) -> Void

    var body: some View {
        Section {
            if canUseNFC { button(.nfc, title: "Use NFC", symbol: "wave.3.right") }
            button(.cable, title: "Use Cable", symbol: "cable.connector")
        } footer: {
            if active == .cable {
                Text(cableHint)
            } else if let error, !ErrorText.isCancellation(error) {
                Label {
                    Text(verbatim: ErrorText.message(for: error))
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .foregroundStyle(.red)
                .accessibilityIdentifier("hardwareKey.error")
            }
        }
    }

    private func button(_ connection: CardConnection, title: LocalizedStringKey, symbol: String) -> some View {
        Button {
            start(connection)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if active == connection { ProgressView() }
            }
        }
        .disabled(!isEnabled || active != nil)
        .accessibilityIdentifier("hardwareKey.\(connection.rawValue)")
    }
}

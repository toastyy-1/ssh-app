import SwiftUI

/// Finds text in the screen and in the scrollback.
struct FindBar: View {
    let controller: TerminalController
    let close: () -> Void

    @State private var text = ""
    @State private var match: (index: Int, total: Int)?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Find", text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
                .onSubmit {
                    find(forward: false)
                    isFocused = true
                }
                .accessibilityIdentifier("terminal.find")
            if !text.isEmpty { result }
            Button("Previous", systemImage: "chevron.up") { find(forward: false) }
                .disabled(match == nil)
            Button("Next", systemImage: "chevron.down") { find(forward: true) }
                .disabled(match == nil)
            Button("Close", systemImage: "xmark", action: close)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(FindButtonStyle())
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onAppear { isFocused = true }
        .onDisappear { controller.endFind() }
        // The newest text is at the bottom, so the search goes up from there.
        .onChange(of: text) { find(forward: false) }
    }

    private var result: some View {
        Group {
            if let match {
                Text("\(match.index) of \(match.total)")
            } else {
                Text("None")
            }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.secondary)
        .fixedSize()
    }

    private func find(forward: Bool) {
        match = controller.find(text, forward: forward)
    }
}

private struct FindButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(width: 40, height: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.4 : isEnabled ? 1 : 0.3)
    }
}

import SwiftUI

/// One key with text or a symbol.
struct KeyBarKey: View {
    private let content: KeyBarLabel
    private let id: String
    private let label: LocalizedStringKey
    private let action: () -> Void

    /// - Parameter phase: set this only for a modifier key.
    init(
        _ text: String, id: String, label: LocalizedStringKey, phase: ModifierState.Phase? = nil,
        action: @escaping () -> Void
    ) {
        content = KeyBarLabel(text: text, phase: phase)
        self.id = id
        self.label = label
        self.action = action
    }

    init(symbol: String, id: String, label: LocalizedStringKey, action: @escaping () -> Void) {
        content = KeyBarLabel(symbol: symbol)
        self.id = id
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) { content }
            .buttonStyle(KeyBarButtonStyle())
            .accessibilityLabel(label)
            .accessibilityValue(content.phase?.accessibilityText ?? Text(verbatim: ""))
            .accessibilityIdentifier("keybar.\(id)")
    }
}

/// A modifier that is on has a filled background. A locked modifier also has a line under the text.
struct KeyBarLabel: View {
    var text = ""
    var symbol: String?
    var phase: ModifierState.Phase?

    private var isOn: Bool { phase == .once || phase == .locked }

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol)
            } else {
                Text(verbatim: text)
                    .underline(phase == .locked)
            }
        }
        .font(.system(.callout, design: text.count == 1 ? .monospaced : .rounded, weight: .medium))
        .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
        .padding(.horizontal, 8)
        .frame(minWidth: 40)
        .frame(height: 32)
        .background(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.clear), in: .capsule)
        .padding(.horizontal, 2)
        .frame(height: KeyBar.keySize)
        .contentShape(.rect)
    }
}

struct KeyBarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.45 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

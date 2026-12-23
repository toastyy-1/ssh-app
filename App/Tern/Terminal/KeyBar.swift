import SwiftUI

/// The row of keys that an iPhone keyboard does not have. It is a part of the screen and not of the keyboard, so it
/// stays when the keyboard is hidden, and it needs no special code for rotation.
struct KeyBar: View {
    let controller: TerminalController
    let showSnippets: () -> Void

    @Environment(Preferences.self) private var preferences
    @State private var taps = 0

    static let keySize: CGFloat = 44

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                keys
                    .mask { fade }
                    .glassEffect(.regular, in: .capsule)
                ArrowPad(controller: controller)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        // Keys have a fixed height, so very large text cannot fit.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.impact(weight: .light), trigger: taps) { _, _ in preferences.hapticsEnabled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Terminal keys")
    }

    private var keys: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                KeyBarKey("esc", id: "esc", label: "Escape") { press(.escape) }
                controlKey
                KeyBarKey("alt", id: "alt", label: "Alt", phase: controller.alt.phase) {
                    taps += 1
                    controller.tapAlt()
                }
                KeyBarKey("tab", id: "tab", label: "Tab") { press(.tab) }
                // The iPhone keyboard needs two taps for these, so they come before everything that has another way.
                ForEach(KeyBarSymbol.common) { symbolKey($0) }
                keyboardKey
                KeyBarKey(symbol: "text.badge.plus", id: "snippets", label: "Snippets", action: showSnippets)
                pasteKey
                ForEach(KeyBarSymbol.more) { symbolKey($0) }
                KeyBarKey("home", id: "home", label: "Home") { press(.home) }
                KeyBarKey("end", id: "end", label: "End") { press(.end) }
                KeyBarKey("pgup", id: "pgup", label: "Page up") { press(.pageUp) }
                KeyBarKey("pgdn", id: "pgdn", label: "Page down") { press(.pageDown) }
                functionKeys
            }
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .frame(height: Self.keySize)
    }

    /// Shows that there is more behind the edge.
    private var fade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 10)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 24)
        }
    }

    // MARK: Keys

    /// A tap turns ctrl on. A long press shows the common combinations.
    private var controlKey: some View {
        Menu {
            ForEach(ControlShortcut.all) { shortcut in
                Button {
                    taps += 1
                    controller.pressControl(shortcut.letter)
                } label: {
                    Text(verbatim: "^\(shortcut.letter)")
                    Text(shortcut.meaning)
                }
            }
        } label: {
            KeyBarLabel(text: "ctrl", phase: controller.control.phase)
        } primaryAction: {
            taps += 1
            controller.tapControl()
        }
        .menuStyle(.button)
        .buttonStyle(KeyBarButtonStyle())
        .accessibilityLabel("Control")
        .accessibilityValue(controller.control.phase.accessibilityText)
        .accessibilityHint("Touch and hold for common combinations")
        .accessibilityIdentifier("keybar.ctrl")
    }

    private var keyboardKey: some View {
        KeyBarKey(
            symbol: controller.isFocused ? "keyboard.chevron.compact.down" : "keyboard",
            id: "keyboard", label: controller.isFocused ? "Hide keyboard" : "Show keyboard"
        ) {
            if controller.isFocused { controller.blur() } else { controller.focus() }
        }
    }

    /// The system button reads the pasteboard without a permission dialog, because iOS knows that the user tapped it.
    private var pasteKey: some View {
        PasteButton(payloadType: String.self) { @Sendable [controller] texts in
            // SwiftUI does not promise that this runs on the main thread.
            Task { @MainActor in controller.paste(texts.joined(separator: "\n")) }
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(.gray)
        .frame(minWidth: Self.keySize, minHeight: Self.keySize)
        .accessibilityIdentifier("keybar.paste")
    }

    private func symbolKey(_ symbol: KeyBarSymbol) -> some View {
        KeyBarKey(symbol.text, id: symbol.text, label: symbol.name) {
            taps += 1
            controller.type(symbol.text)
        }
    }

    private var functionKeys: some View {
        Menu {
            ForEach(1...12, id: \.self) { number in
                Button { press(.function(number)) } label: { Text(verbatim: "F\(number)") }
            }
        } label: {
            KeyBarLabel(text: "F1–12")
        }
        .menuStyle(.button)
        .buttonStyle(KeyBarButtonStyle())
        .accessibilityLabel("Function keys")
        .accessibilityIdentifier("keybar.function")
    }

    private func press(_ key: TerminalKey) {
        taps += 1
        controller.press(key)
    }
}

extension ModifierState.Phase {
    var accessibilityText: Text {
        switch self {
        case .off: Text("Off")
        case .once: Text("On for the next key")
        case .locked: Text("Locked")
        }
    }
}

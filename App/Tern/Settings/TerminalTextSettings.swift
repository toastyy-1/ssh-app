import SwiftUI

struct TerminalTextSettings: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                TerminalSample(
                    theme: TerminalTheme.named(preferences.themeID), fontSize: preferences.fontSize,
                    cursorStyle: preferences.cursorStyle, cursorBlinks: preferences.cursorBlinks
                )
                .listRowInsets(EdgeInsets())
            }
            Section {
                Slider(value: $preferences.fontSize, in: Preferences.fontSizes, step: 1) {
                    Text("Text Size")
                } minimumValueLabel: {
                    Image(systemName: "textformat.size.smaller").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "textformat.size.larger").accessibilityHidden(true)
                }
                .accessibilityValue("\(Int(preferences.fontSize)) points")
                if preferences.fontSize != Preferences.defaultFontSize {
                    Button("Use Default Size") { preferences.fontSize = Preferences.defaultFontSize }
                }
            } header: {
                Text("Text Size: \(Int(preferences.fontSize))")
            } footer: {
                Text("In the terminal, you can also pinch to change the size.")
            }
            Section("Cursor") {
                Picker("Shape", selection: $preferences.cursorStyle) {
                    ForEach(CursorStyle.allCases) { Text($0.title) }
                }
                Toggle("Blink", isOn: $preferences.cursorBlinks)
            }
        }
        .navigationTitle("Text and Cursor")
        .navigationBarTitleDisplayMode(.inline)
    }
}

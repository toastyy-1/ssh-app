import SwiftUI

struct TerminalBehaviourSettings: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                Picker("Scrollback", selection: $preferences.scrollbackLines) {
                    ForEach(choices, id: \.self) { Text("\($0) lines") }
                }
            } footer: {
                Text("Tern keeps this many lines above the screen for each session. More lines need more memory.")
            }
            Section {
                Toggle("Keep Screen On", isOn: $preferences.keepsScreenOn)
                Toggle("Haptics", isOn: $preferences.hapticsEnabled)
            } footer: {
                Text("The screen stays on only while a terminal is open.")
            }
            Section {
                Toggle("Ask Before Pasting Several Lines", isOn: $preferences.confirmsMultilinePaste)
            } footer: {
                Text("A server can run each line as a command immediately.")
            }
            Section {
                Toggle("Servers Can Copy to the Clipboard", isOn: $preferences.allowsClipboardWrite)
            } footer: {
                if preferences.allowsClipboardWrite {
                    Label {
                        Text(
                            "A dangerous server can replace the text on your clipboard without a sign. Check before you paste."
                        )
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                } else {
                    Text(
                        "Some programs, such as tmux and vim, can put text on your clipboard. Servers can never read it."
                    )
                }
            }
        }
        .navigationTitle("Behaviour")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The stored value can be between two choices. Without it, the picker would show nothing.
    private var choices: [Int] {
        Set(Preferences.scrollbackChoices + [preferences.scrollbackLines]).sorted()
    }
}

import SwiftUI
import TernCore

/// The third tab. Each section has one topic, and long lists of switches are one level deeper.
struct SettingsRoot: View {
    @Environment(Vault.self) private var vault
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $preferences.lockDelay) {
                        ForEach(LockDelay.allCases) { Text($0.title) }
                    } label: {
                        SettingsLabel("Lock Tern", symbol: "faceid", color: .green)
                    }
                    NavigationLink {
                        KeyList()
                    } label: {
                        SettingsLabel("Keys", symbol: "key.horizontal.fill", color: .orange)
                    }
                    .accessibilityIdentifier("settings.keys")
                    NavigationLink {
                        KnownHostList()
                    } label: {
                        SettingsLabel("Known Servers", symbol: "checkmark.shield.fill", color: .blue)
                    }
                    .accessibilityIdentifier("settings.knownHosts")
                    NavigationLink {
                        DownloadsView()
                    } label: {
                        SettingsLabel("Downloads", symbol: "arrow.down.circle.fill", color: .cyan)
                    }
                    Button("Lock Now") { vault.lock() }
                } header: {
                    Text("Security")
                } footer: {
                    Text("Tern locks when you leave the app for this time. Face ID or your passcode opens it.")
                }

                Section("Terminal") {
                    NavigationLink {
                        ThemePicker()
                    } label: {
                        LabeledContent {
                            Text(verbatim: TerminalTheme.named(preferences.themeID).name)
                        } label: {
                            SettingsLabel("Theme", symbol: "paintpalette.fill", color: .purple)
                        }
                    }
                    NavigationLink {
                        TerminalTextSettings()
                    } label: {
                        SettingsLabel("Text and Cursor", symbol: "textformat.size", color: .blue)
                    }
                    NavigationLink {
                        TerminalBehaviourSettings()
                    } label: {
                        SettingsLabel("Behaviour", symbol: "slider.horizontal.3", color: .gray)
                    }
                }

                Section {
                    Picker(selection: $preferences.appearance) {
                        ForEach(Appearance.allCases) { Text($0.title) }
                    } label: {
                        SettingsLabel("Appearance", symbol: "circle.lefthalf.filled", color: .indigo)
                    }
                    NavigationLink {
                        UpdateSettingsView()
                    } label: {
                        SettingsLabel("Updates", symbol: "arrow.down.app.fill", color: .teal)
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsLabel("About", symbol: "info", color: .gray)
                    }
                }

                EraseSection()
            }
            .navigationTitle("Settings")
        }
    }
}

/// A row title with an icon, as in the Settings app.
private struct SettingsLabel: View {
    private let title: LocalizedStringKey
    private let symbol: String
    private let color: Color

    init(_ title: LocalizedStringKey, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            SymbolTile(symbol: symbol, color: color, size: 28)
        }
    }
}

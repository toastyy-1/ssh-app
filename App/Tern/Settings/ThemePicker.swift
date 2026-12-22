import SwiftUI

/// All themes with their real colours.
struct ThemePicker: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        let selected = TerminalTheme.named(preferences.themeID).id
        List {
            ForEach(TerminalTheme.all) { theme in
                Button {
                    preferences.themeID = theme.id
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        TerminalSample(theme: theme, fontSize: 12)
                            .clipShape(.rect(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator)
                            }
                        HStack {
                            Text(verbatim: theme.name)
                            Spacer()
                            if theme.id == selected {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(Color.primary)
                    .padding(.vertical, 4)
                }
                .accessibilityLabel(Text(verbatim: theme.name))
                .accessibilityAddTraits(theme.id == selected ? .isSelected : [])
            }
        }
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
    }
}

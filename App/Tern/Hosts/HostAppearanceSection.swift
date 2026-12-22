import SwiftUI
import TernCore

/// Group, colour and symbol.
struct HostAppearanceSection: View {
    @Binding var draft: HostDraft
    let groups: [String]

    var body: some View {
        Section("Appearance") {
            HStack {
                TextField("Group (optional)", text: $draft.group)
                    .textInputAutocapitalization(.words)
                if !groups.isEmpty {
                    Menu("Existing Groups", systemImage: "chevron.up.chevron.down") {
                        ForEach(groups, id: \.self) { group in
                            Button {
                                draft.group = group
                            } label: {
                                Text(verbatim: group)
                            }
                        }
                    }
                    .labelStyle(.iconOnly)
                }
            }
            NavigationLink {
                HostSymbolPicker(symbol: $draft.symbol, tint: $draft.tint)
            } label: {
                LabeledContent("Icon") { HostSymbol(symbol: draft.symbol, tint: draft.tint, size: 30) }
            }
        }
    }
}

struct HostSymbolPicker: View {
    @Binding var symbol: String
    @Binding var tint: Host.Tint
    private let columns = [GridItem(.adaptive(minimum: 48), spacing: 12)]

    var body: some View {
        Form {
            Section {
                HostSymbol(symbol: symbol, tint: tint, size: 84)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section("Colour") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Host.Tint.allCases, id: \.self) { tintButton($0) }
                }
                .padding(.vertical, 4)
            }
            Section("Symbol") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Host.symbols, id: \.self) { symbolButton($0) }
                }
                .padding(.vertical, 4)
            }
        }
        // Many buttons in one row: without this style, a tap on the row presses all of them.
        .buttonStyle(.borderless)
        .navigationTitle("Icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tintButton(_ value: Host.Tint) -> some View {
        Button {
            tint = value
        } label: {
            Circle()
                .fill(value.color.gradient)
                .frame(width: 36, height: 36)
                .padding(4)
                .overlay {
                    if value == tint { Circle().strokeBorder(value.color, lineWidth: 2) }
                }
                .frame(width: 48, height: 48)
        }
        .accessibilityLabel(Text(verbatim: value.label))
        .accessibilityAddTraits(value == tint ? .isSelected : [])
    }

    private func symbolButton(_ value: String) -> some View {
        Button {
            symbol = value
        } label: {
            Image(systemName: value)
                .font(.title3)
                .foregroundStyle(value == symbol ? Color.white : Color.primary)
                .frame(width: 48, height: 48)
                .background(value == symbol ? tint.color : Color.clear, in: .circle)
        }
        .accessibilityLabel(Text(verbatim: Self.label(for: value)))
        .accessibilityAddTraits(value == symbol ? .isSelected : [])
    }

    /// `building.2` gives "building".
    private static func label(for symbol: String) -> String {
        symbol.split(separator: ".").filter { Int($0) == nil }.joined(separator: " ")
    }
}

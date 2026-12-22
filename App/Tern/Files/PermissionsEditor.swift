import SwiftUI
import TernCore
import TernSFTP

/// Changes who can read, change or run a file.
struct PermissionsEditor: View {
    let file: RemoteFile
    let onSave: (PermissionBits) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var bits: PermissionBits
    @State private var octal: String

    init(file: RemoteFile, onSave: @escaping (PermissionBits) -> Void) {
        self.file = file
        self.onSave = onSave
        let bits = PermissionBits(file.permissions ?? 0)
        _bits = State(initialValue: bits)
        _octal = State(initialValue: bits.octal)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // The table does not fit on the screen with very large text. Then use a normal list.
                    if typeSize.isAccessibilitySize { toggles } else { table }
                } footer: {
                    if file.kind == .directory {
                        Text("For a folder, “Run” means that a person can open it.")
                    }
                }
                Section {
                    LabeledContent("Number") {
                        TextField("Number", text: $octal)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                    LabeledContent("Text") { Text(verbatim: bits.text).monospaced() }
                } footer: {
                    if PermissionBits(octal: octal) == nil {
                        ProblemText("Use three or four digits from 0 to 7, for example 644.")
                    }
                }
            }
            .onChange(of: octal) { _, text in
                if let new = PermissionBits(octal: text) { bits = new }
            }
            .onChange(of: bits) { _, new in
                // Do not replace the text while the user types the same value, for example `0644`.
                if PermissionBits(octal: octal) != new { octal = new.octal }
            }
            .navigationTitle(Text(verbatim: file.shownName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        onSave(bits)
                    }
                    .disabled(PermissionBits(octal: octal) == nil || bits == PermissionBits(file.permissions ?? 0))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var table: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(PermissionBits.Right.allCases) { right in
                    Text(right.title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(PermissionBits.Who.allCases) { who in
                GridRow {
                    Text(who.title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(PermissionBits.Right.allCases) { cell(who, $0) }
                }
            }
        }
        .buttonStyle(.borderless)
    }

    private func cell(_ who: PermissionBits.Who, _ right: PermissionBits.Right) -> some View {
        Button {
            bits[who, right].toggle()
        } label: {
            Image(systemName: bits[who, right] ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(bits[who, right] ? Color.accentColor : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: "\(who.title), \(right.title)"))
        .accessibilityValue(bits[who, right] ? "On" : "Off")
    }

    private var toggles: some View {
        ForEach(PermissionBits.Who.allCases) { who in
            ForEach(PermissionBits.Right.allCases) { right in
                Toggle(isOn: $bits[who, right]) { Text(verbatim: "\(who.title): \(right.title)") }
            }
        }
    }
}

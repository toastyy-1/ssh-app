import SwiftUI
import TernCore

struct KeyRow: View {
    let key: KeyRecord
    /// Extra text at the end of the second line, for example "Used by 2 servers".
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: key.name)
            Label {
                Text(verbatim: [key.kind.title, note].compactMap(\.self).joined(separator: " · "))
            } icon: {
                Image(systemName: key.kind.symbol)
                    .foregroundStyle(key.kind == .secureEnclaveP256 ? Color.green : Color.secondary)
            }
            .labelIconToTitleSpacing(5)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

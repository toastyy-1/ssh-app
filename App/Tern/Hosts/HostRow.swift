import SwiftUI
import TernCore

struct HostRow: View {
    let host: Host
    let isConnected: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            HostSymbol(host)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: host.displayName)
                    .font(.body)
                Text(verbatim: host.address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            Spacer(minLength: 8)
            if isConnected {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        // Without this, the list shows the text of a button in the accent colour.
        .foregroundStyle(Color.primary)
    }
}

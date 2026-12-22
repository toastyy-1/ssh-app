import SwiftUI
import TernCore

/// A white symbol on a coloured rounded rectangle, as in the Settings app. It is decoration, so VoiceOver skips it.
struct SymbolTile: View {
    let symbol: String
    let color: Color
    @ScaledMetric private var size: CGFloat

    init(symbol: String, color: Color, size: CGFloat = 30) {
        self.symbol = symbol
        self.color = color
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .rect(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The picture of a server.
struct HostSymbol: View {
    let symbol: String
    let tint: Host.Tint
    var size: CGFloat = 36

    var body: some View {
        SymbolTile(symbol: symbol, color: tint.color, size: size)
    }
}

extension HostSymbol {
    init(_ host: Host) {
        self.init(symbol: host.symbol, tint: host.tint)
    }
}

extension Host.Tint {
    var color: Color {
        switch self {
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .indigo: .indigo
        case .gray: .gray
        }
    }

    /// For VoiceOver.
    var label: String { rawValue.capitalized }
}

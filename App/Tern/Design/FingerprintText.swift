import SwiftUI

/// Splits a fingerprint into short groups. A person can compare groups of four characters, but not a line of 43.
nonisolated enum FingerprintFormat {
    /// `SHA256:abcdefgh` gives `("SHA256", ["abcd", "efgh"])`.
    static func parts(of fingerprint: String) -> (algorithm: String?, groups: [String]) {
        var value = fingerprint[...]
        var algorithm: String?
        if let colon = fingerprint.firstIndex(of: ":") {
            algorithm = String(fingerprint[..<colon])
            value = fingerprint[fingerprint.index(after: colon)...]
        }
        var groups: [String] = []
        while !value.isEmpty {
            groups.append(String(value.prefix(4)))
            value = value.dropFirst(4)
        }
        return (algorithm, groups)
    }

    /// One short line for lists.
    static func short(_ fingerprint: String) -> String {
        let parts = parts(of: fingerprint)
        return parts.groups.prefix(3).joined(separator: " ") + (parts.groups.count > 3 ? "…" : "")
    }
}

/// A complete fingerprint in groups that are easy to compare.
struct FingerprintText: View {
    private let fingerprint: String
    private let parts: (algorithm: String?, groups: [String])

    init(_ fingerprint: String) {
        self.fingerprint = fingerprint
        parts = FingerprintFormat.parts(of: fingerprint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let algorithm = parts.algorithm {
                Text(verbatim: algorithm)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: parts.groups.joined(separator: " "))
                .font(.callout.monospaced())
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Fingerprint"))
        // Upper and lower case are different values, so VoiceOver must read each character.
        .accessibilityValue(
            Text(verbatim: parts.groups.joined(separator: ", ")).speechSpellsOutCharacters()
        )
        .contextMenu {
            Button("Copy Fingerprint", systemImage: "doc.on.doc") { LocalPasteboard.copy(fingerprint) }
        }
    }
}

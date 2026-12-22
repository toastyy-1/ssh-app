import Foundation
import TernCore

/// A link from the terminal that the user must confirm. The server chose the text and the address, so they can differ.
nonisolated struct LinkRequest: Identifiable, Equatable, Sendable {
    let url: URL
    /// The server that the link opens. The most important part for the decision.
    let host: String

    var id: String { url.absoluteString }
    var isEncrypted: Bool { url.scheme?.lowercased() == "https" }

    static let maximumLength = 2000

    /// Nil if Tern does not open this link. Only web links are permitted, because other schemes can start actions in
    /// other apps.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= Self.maximumLength,
            !text.unicodeScalars.contains(where: UntrustedText.isUnsafe),
            let parts = URLComponents(string: text), let url = parts.url,
            let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
            // `https://bank.example@evil.example` looks like a link to the bank.
            parts.user == nil, parts.password == nil,
            // The encoded form shows letters that only look like Latin letters as `xn--…`.
            let host = parts.encodedHost, !host.isEmpty
        else { return nil }
        self.url = url
        self.host = host
    }
}

import Foundation

/// Reads the text that a user types or pastes into the address field.
public enum HostAddressParser {
    public struct Result: Hashable, Sendable {
        public var username: String?
        public var host: String
        public var port: Int?
    }

    /// Accepts `host`, `user@host`, `user@host:port`, `[v6]:port`, `ssh://user@host:port` and `ssh user@host -p port`.
    /// Returns nil if the text is not a valid address. Unknown `ssh` options are refused and not ignored, because the
    /// user could think that they have an effect.
    public static func parse(_ text: String) -> Result? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var port: Int?
        var username: String?

        if text.lowercased().hasPrefix("ssh://") {
            text = String(text.dropFirst(6))
            if text.hasSuffix("/") { text.removeLast() }
        } else if text.hasPrefix("ssh ") {
            var destination: String?
            var words = text.split(separator: " ").dropFirst().map(String.init)[...]
            while let word = words.popFirst() {
                switch word {
                case "-p":
                    guard port == nil, let value = words.popFirst().flatMap(parsePort) else { return nil }
                    port = value
                case "-l":
                    guard username == nil, let value = words.popFirst() else { return nil }
                    username = value
                default:
                    guard !word.hasPrefix("-"), destination == nil else { return nil }
                    destination = word
                }
            }
            guard let destination else { return nil }
            text = destination
        }

        if let at = text.lastIndex(of: "@") {
            guard username == nil else { return nil }
            username = String(text[..<at])
            text = String(text[text.index(after: at)...])
        }

        if text.hasPrefix("[") {
            guard let close = text.firstIndex(of: "]") else { return nil }
            let rest = text[text.index(after: close)...]
            if !rest.isEmpty {
                guard port == nil, rest.first == ":", let value = parsePort(String(rest.dropFirst())) else { return nil }
                port = value
            }
            text = String(text[text.index(after: text.startIndex)..<close])
            guard text.contains(":") else { return nil }
        } else if text.filter({ $0 == ":" }).count == 1, let colon = text.firstIndex(of: ":") {
            guard port == nil, let value = parsePort(String(text[text.index(after: colon)...])) else { return nil }
            port = value
            text = String(text[..<colon])
        }

        guard isValidHost(text) else { return nil }
        if let username, !isValidUsername(username) { return nil }
        return Result(username: username, host: text, port: port)
    }

    public static func parsePort(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(text),
            (1...65535).contains(value)
        else { return nil }
        return value
    }

    /// Checks a DNS name, an IPv4 address or an IPv6 address (with an optional zone). International names must be in
    /// ASCII (punycode) form, so that a look-alike letter cannot hide in a name.
    public static func isValidHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253, host.allSatisfy({ $0.isASCII }) else { return false }
        if host.contains(":") {
            let parts = host.split(separator: "%", omittingEmptySubsequences: false)
            guard parts.count <= 2, parts[0].filter({ $0 == ":" }).count >= 2,
                parts[0].allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." })
            else { return false }
            return parts.count == 1 || (!parts[1].isEmpty && parts[1].allSatisfy { $0.isLetter || $0.isNumber })
        }
        let name = host.hasSuffix(".") ? host.dropLast() : host[...]
        return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
    }

    public static func isValidUsername(_ name: String) -> Bool {
        (1...256).contains(name.utf8.count) && !name.hasPrefix("-")
            && name.unicodeScalars.allSatisfy { !UntrustedText.isUnsafe($0) && $0 != " " }
    }
}

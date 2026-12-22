import Foundation
import TernCore

/// Works on the text of remote paths. It does not talk to the server.
///
/// All functions compare bytes and not characters. In Swift, `/` and a combining mark after it are one character that
/// is not equal to `/`, but for the server it is a separator.
public enum RemotePath {
    private static let slash = UInt8(ascii: "/")

    /// Adds one or more components to a path. `name` is always relative, also if it starts with `/`.
    public static func join(_ base: String, _ name: String) -> String {
        String(decoding: join(Array(base.utf8), Array(name.utf8)), as: UTF8.self)
    }

    /// `/a/b` gives `/a`, `/a` and `/` give `/`, `a` gives `.`.
    public static func parent(_ path: String) -> String {
        String(decoding: parent(Array(path.utf8)), as: UTF8.self)
    }

    /// `/a/b` and `/a/b/` give `b`, `/` gives `/`.
    public static func lastComponent(_ path: String) -> String {
        String(decoding: lastComponent(Array(path.utf8)), as: UTF8.self)
    }

    /// A name that is safe as a local file name: no `/`, no `..`, not empty, not hidden by accident, at most 200 bytes.
    ///
    /// The result is one path component. Two different names can give the same result, so the caller must check if the
    /// local file exists.
    public static func safeLocalName(_ name: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: name.unicodeScalars.filter { $0 != "/" && !UntrustedText.isUnsafe($0) })
        var clean = String(scalars.drop { $0 == "." || $0.properties.isWhitespace })
            .trimmingCharacters(in: .whitespaces)
        clean = shortened(clean, limit: 199)
        if clean.isEmpty { return "file" }
        // `Inbox` belongs to iOS. The others are devices on Windows, where the user can copy the file later.
        let stem = clean.prefix { $0 != "." }.trimmingCharacters(in: .whitespaces).lowercased()
        return clean.lowercased() == "inbox" || deviceNames.contains(stem) ? "_" + clean : clean
    }

    private static let deviceNames = Set(
        ["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] }
    )

    /// Cuts the middle of the name, so that the file type stays visible.
    private static func shortened(_ name: String, limit: Int) -> String {
        guard name.utf8.count > limit else { return name }
        var suffix = ""
        if let dot = name.lastIndex(of: "."), dot != name.startIndex, name[dot...].utf8.count <= 20 {
            suffix = String(name[dot...])
        }
        var stem = String.UnicodeScalarView()
        var count = suffix.utf8.count
        for scalar in name.unicodeScalars {
            count += UTF8.width(scalar)
            if count > limit { break }
            stem.append(scalar)
        }
        return String(stem) + suffix
    }

    // MARK: Bytes

    static func join(_ base: [UInt8], _ name: [UInt8]) -> [UInt8] {
        let name = name.drop { $0 == slash }
        if base.isEmpty { return Array(name) }
        return base.last == slash ? base + name : base + [slash] + name
    }

    static func parent(_ path: [UInt8]) -> [UInt8] {
        guard let first = path.first else { return Array(".".utf8) }
        let trimmed = withoutTrailingSlashes(path[...])
        guard let end = trimmed.lastIndex(of: slash) else { return first == slash ? [slash] : Array(".".utf8) }
        let parent = withoutTrailingSlashes(trimmed[..<end])
        return parent.isEmpty ? [slash] : Array(parent)
    }

    static func lastComponent(_ path: [UInt8]) -> [UInt8] {
        let trimmed = withoutTrailingSlashes(path[...])
        if trimmed.isEmpty { return path.isEmpty ? [] : [slash] }
        return Array(trimmed.suffix(while: { $0 != slash }))
    }

    private static func withoutTrailingSlashes(_ path: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        path.prefix((path.lastIndex { $0 != slash } ?? path.startIndex - 1) + 1 - path.startIndex)
    }

    /// False for names that a listing must not contain. A hostile server could use them to reach a different folder.
    static func isComponent(_ name: [UInt8]) -> Bool {
        !name.isEmpty && name != Array(".".utf8) && name != Array("..".utf8) && !name.contains(slash)
            && !name.contains(0)
    }

    // MARK: Text and bytes

    /// The bytes for the server.
    ///
    /// U+FFFD shows that the original name was not valid UTF-8, see ``text(_:)``. The original bytes are lost, so an
    /// operation could reach a different file. It is better to refuse.
    static func bytes(_ path: String) throws(SFTPError) -> [UInt8] {
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, !bytes.contains(0) else { throw .failure("The path is not valid.") }
        guard !path.unicodeScalars.contains("\u{FFFD}") else {
            throw .failure("This name is not valid UTF-8 text. Tern cannot use it.")
        }
        return bytes
    }

    /// The text for the user. A byte that is not UTF-8 becomes U+FFFD and its two hexadecimal digits, so that different
    /// names stay different. ``bytes(_:)`` refuses such a text.
    static func text(_ bytes: [UInt8]) -> String {
        if let text = String(validating: bytes, as: UTF8.self) { return text }
        var output = String.UnicodeScalarView()
        var position = 0
        var parser = Unicode.UTF8.ForwardParser()
        var iterator = bytes.makeIterator()
        while true {
            switch parser.parseScalar(from: &iterator) {
            case .valid(let encoded):
                output.append(Unicode.UTF8.decode(encoded))
                position += encoded.count
            case .error(let length):
                for byte in bytes[position..<min(position + length, bytes.count)] {
                    output.append("\u{FFFD}")
                    output.append(contentsOf: (byte < 16 ? "0" : "").unicodeScalars)
                    output.append(contentsOf: String(byte, radix: 16, uppercase: true).unicodeScalars)
                }
                position += length
            case .emptyInput:
                return String(output)
            }
        }
    }
}

extension BidirectionalCollection {
    /// The longest end of the collection in which each element agrees with the condition.
    fileprivate func suffix(while condition: (Element) -> Bool) -> SubSequence {
        self[(lastIndex { !condition($0) }.map { index(after: $0) } ?? startIndex)...]
    }
}

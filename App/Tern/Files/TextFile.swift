import Foundation

/// The text of a remote file. It keeps the line endings of the file, so that an edit does not change other lines.
nonisolated struct TextFile: Equatable, Sendable {
    var text: String
    private let usesCRLF: Bool

    /// Returns nil if the data is not UTF-8 text. A different encoding would be damaged by a save.
    init?(_ data: Data) {
        // Not `String(data:encoding:)`: it removes a byte order mark, and a save would then change the file.
        guard !data.contains(0), let text = String(validating: data, as: UTF8.self) else { return nil }
        // `\r\n` is one character in Swift, so count the scalars. Files with mixed line endings stay as they are.
        var lineFeeds = 0
        var pairs = 0
        var previous: UInt8 = 0
        for byte in data {
            if byte == 0x0A {
                lineFeeds += 1
                if previous == 0x0D { pairs += 1 }
            }
            previous = byte
        }
        usesCRLF = lineFeeds > 0 && lineFeeds == pairs
        self.text = usesCRLF ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
    }

    var data: Data {
        Data((usesCRLF ? text.replacingOccurrences(of: "\n", with: "\r\n") : text).utf8)
    }

    /// True if the start of a file looks like text.
    static func looksLikeText(_ start: Data) -> Bool {
        guard !start.contains(0) else { return false }
        // The end can cut a character of up to four bytes.
        return start.isEmpty
            || (0...min(3, start.count - 1)).contains { String(validating: start.dropLast($0), as: UTF8.self) != nil }
    }
}

/// What the app remembers about a file to find out if somebody else changed it.
nonisolated struct FileVersion: Equatable, Sendable {
    var size: UInt64?
    var modifiedAt: Date?
}

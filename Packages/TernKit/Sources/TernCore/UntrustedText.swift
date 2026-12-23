import Foundation

/// Cleans text that comes from a server before the app shows it outside the terminal: titles, banners, prompts and
/// file names. It removes control characters, bidirectional overrides and invisible characters, which an attacker can
/// use to imitate other text.
public enum UntrustedText {
    public static func isUnsafe(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: true
        default: false
        }
    }

    /// One line, at most `limit` characters.
    public static func singleLine(_ text: String, limit: Int = 200) -> String {
        clean(text, keepsNewlines: false, limit: limit)
    }

    /// Keeps line breaks. Use this for banners and long prompts.
    public static func multiline(_ text: String, limit: Int = 4000) -> String {
        clean(text, keepsNewlines: true, limit: limit)
    }

    private static func clean(_ text: String, keepsNewlines: Bool, limit: Int) -> String {
        var output = String.UnicodeScalarView()
        var count = 0
        // The limit counts scalars, not characters: one character can hold any number of combining marks.
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            if count == limit {
                output.append("…")
                break
            }
            if scalar == "\n" || scalar == "\t" {
                output.append(scalar == "\n" && keepsNewlines ? "\n" : " ")
            } else if isUnsafe(scalar) {
                continue
            } else {
                output.append(scalar)
            }
            count += 1
        }
        return String(output).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Decides if the app must ask before it pastes text into a terminal.
public enum PasteInspector {
    public struct Report: Hashable, Sendable {
        public var lineCount: Int
        public var hasControlCharacters: Bool
        public var needsConfirmation: Bool { lineCount > 1 || hasControlCharacters }
    }

    public static func inspect(_ text: String) -> Report {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let body = normal.hasSuffix("\n") ? String(normal.dropLast()) : normal
        // A line break at the end also runs the command, so it counts as a second line.
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false).count + (body == normal ? 0 : 1)
        let control = normal.unicodeScalars.contains { $0 != "\n" && $0 != "\t" && UntrustedText.isUnsafe($0) }
        return Report(lineCount: lines, hasControlCharacters: control)
    }

    /// For a preview: replaces each invisible or direction-changing character with a mark such as `⟨U+202E⟩`. Joiners
    /// inside an emoji also get a mark, because the preview must not hide anything.
    public static func visible(_ text: String) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar != "\n", scalar != "\t", UntrustedText.isUnsafe(scalar) {
                let code = String(scalar.value, radix: 16, uppercase: true)
                let zeros = String(repeating: "0", count: max(0, 4 - code.count))
                output.append(contentsOf: "⟨U+\(zeros)\(code)⟩".unicodeScalars)
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }

    /// Removes control characters except tab and line breaks. This also removes ESC, so pasted text cannot end
    /// bracketed paste mode.
    public static func sanitized(_ text: String) -> String {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return String(
            String.UnicodeScalarView(
                normal.unicodeScalars.filter {
                    $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control
                }
            )
        )
    }
}

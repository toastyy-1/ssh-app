import Foundation
import TernCore

/// The bytes for pasted text and for snippets.
nonisolated enum PasteEncoder {
    private static let start = Array("\u{1b}[200~".utf8)
    private static let end = Array("\u{1b}[201~".utf8)

    /// - Parameter runsLastLine: put a line break at the end outside the brackets, so that the shell runs the command.
    ///   For text from the pasteboard this is false: with bracketed paste the shell then waits for the return key.
    static func bytes(for text: String, bracketed: Bool, runsLastLine: Bool = false) -> [UInt8] {
        // This removes ESC, so the text cannot contain the end mark of bracketed paste.
        var text = PasteInspector.sanitized(text)
        let runs = runsLastLine && text.hasSuffix("\n")
        if runs { text.removeLast() }
        var bytes = text.utf8.map { $0 == 0x0a ? 0x0d : $0 }
        if bracketed, !bytes.isEmpty { bytes = start + bytes + end }
        return runs ? bytes + [0x0d] : bytes
    }
}

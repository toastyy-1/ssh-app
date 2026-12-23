import Foundation

/// Builds text for a POSIX shell.
public enum ShellText {
    /// Puts text in single quotes, so that the shell does not interpret it.
    public static func quoted(_ text: String) -> String {
        // Work with scalars. A search for the character `'` does not find a `'` that has a combining mark after it.
        var output = "'".unicodeScalars
        for scalar in text.unicodeScalars {
            if scalar == "'" { output.append(contentsOf: "'\\''".unicodeScalars) } else { output.append(scalar) }
        }
        output.append("'")
        return String(output)
    }

    /// tmux does not permit `.` and `:` in a session name. We permit a small safe set.
    public static func isValidTmuxSessionName(_ name: String) -> Bool {
        (1...64).contains(name.count) && !name.hasPrefix("-")
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// The command that attaches to a tmux session or creates it. If tmux is not installed, it starts the login shell
    /// and prints one line. Returns nil if the name is not valid.
    public static func tmuxCommand(session: String) -> String? {
        guard isValidTmuxSessionName(session) else { return nil }
        // A remote command does not run in a login shell, so common install folders can be missing from PATH.
        return "PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin:/opt/local/bin\"; "
            + "if command -v tmux >/dev/null 2>&1; then exec tmux new-session -A -s \(quoted(session)); "
            + "else echo 'tmux is not installed on this server. Tern started a normal shell.'; "
            + "exec \"${SHELL:-/bin/sh}\" -l; fi"
    }
}

/// Finds and fills `{{name}}` variables in a snippet.
public struct SnippetTemplate: Hashable, Sendable {
    private enum Part: Hashable, Sendable {
        case text(String)
        case variable(String)
    }
    private let parts: [Part]

    public init(_ command: String) {
        var parts: [Part] = []
        var rest = command[...]
        while let open = rest.range(of: "{{"),
            let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex)
        {
            let name = rest[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespaces)
            let isName = !name.isEmpty && name.count <= 40
                && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == " " }
            if isName {
                parts.append(.text(String(rest[..<open.lowerBound])))
                parts.append(.variable(name))
                rest = rest[close.upperBound...]
            } else {
                // Not a variable, for example a Go template `{{.Names}}`. Keep the text.
                parts.append(.text(String(rest[..<open.upperBound])))
                rest = rest[open.upperBound...]
            }
        }
        parts.append(.text(String(rest)))
        self.parts = parts
    }

    /// Variable names in order, without duplicates.
    public var variables: [String] {
        var seen = Set<String>()
        return parts.compactMap { if case .variable(let name) = $0, seen.insert(name).inserted { name } else { nil } }
    }

    /// The app does not quote values. The user sees the complete command before it goes to the server.
    public func filled(with values: [String: String]) -> String {
        parts.map {
            switch $0 {
            case .text(let text): text
            case .variable(let name): values[name] ?? ""
            }
        }.joined()
    }
}

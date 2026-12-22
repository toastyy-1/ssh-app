import Foundation
import TernCore

nonisolated extension Snippet {
    /// Examples for the empty list. The app adds one only if the user taps it.
    static let starters = [
        Snippet(title: "Disk Usage", command: "df -h", runsImmediately: true),
        Snippet(title: "Follow a Log", command: "tail -f {{file}}"),
        Snippet(title: "Restart a Service", command: "sudo systemctl restart {{service}}"),
    ]

    static func search(_ query: String, in snippets: [Snippet]) -> [Snippet] {
        let query = query.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return snippets }
        return snippets.filter {
            $0.title.localizedStandardContains(query) || $0.command.localizedStandardContains(query)
        }
    }
}

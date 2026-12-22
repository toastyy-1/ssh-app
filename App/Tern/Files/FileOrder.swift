import Foundation
import TernSFTP

nonisolated struct FileOrder: Equatable, Sendable {
    enum Field: String, CaseIterable, Identifiable, Sendable {
        case name, date, size
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    var field = Field.name
    /// The normal direction is A to Z, but newest first and largest first.
    var isReversed = false
    var showsHidden = false

    func apply(to files: [RemoteFile], matching query: String = "") -> [RemoteFile] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return files.filter { file in
            (showsHidden || !file.name.hasPrefix(".")) && (query.isEmpty || file.name.localizedStandardContains(query))
        }
        .sorted(by: isBefore)
    }

    private func isBefore(_ first: RemoteFile, _ second: RemoteFile) -> Bool {
        // Folders stay at the top in each order.
        if (first.kind == .directory) != (second.kind == .directory) { return first.kind == .directory }
        let comparison =
            switch field {
            case .name: ComparisonResult.orderedSame
            case .date: Self.compare(second.modifiedAt ?? .distantPast, first.modifiedAt ?? .distantPast)
            // The size of a folder has no meaning for people, so folders keep the order of their names.
            case .size: first.kind == .directory ? .orderedSame : Self.compare(second.size ?? 0, first.size ?? 0)
            }
        if comparison != .orderedSame { return (comparison == .orderedAscending) != isReversed }
        let names = first.name.localizedStandardCompare(second.name)
        // Two names can be equal for people and different for the server.
        if names == .orderedSame { return first.path < second.path }
        return (names == .orderedAscending) != (field == .name && isReversed)
    }

    private static func compare<Value: Comparable>(_ first: Value, _ second: Value) -> ComparisonResult {
        if first == second { return .orderedSame }
        return first < second ? .orderedAscending : .orderedDescending
    }
}

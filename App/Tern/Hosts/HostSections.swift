import Foundation
import TernCore

nonisolated enum HostOrder: String, CaseIterable, Identifiable, Sendable {
    case name, recent

    var id: Self { self }
    var title: String { self == .name ? "Name" : "Recent" }
    var symbol: String { self == .name ? "textformat" : "clock" }
}

/// One section of the server list.
nonisolated struct HostSection: Identifiable, Equatable {
    /// `group` keeps its kind, so that a group with the name "Favourites" cannot mix with the real favourites.
    enum Kind: Hashable {
        case favourites
        case group(String)
        case others, recent
    }

    let kind: Kind
    var hosts: [Host]

    var id: Kind { kind }

    var title: String {
        switch kind {
        case .favourites: "Favourites"
        case .group(let name): name
        case .others: "Servers"
        case .recent: "Recent"
        }
    }

    static func make(from hosts: [Host], matching query: String = "", order: HostOrder = .name) -> [HostSection] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let found = query.isEmpty ? hosts : hosts.filter { matches($0, query) }

        if order == .recent {
            return found.isEmpty ? [] : [HostSection(kind: .recent, hosts: found.sorted(by: isMoreRecent))]
        }

        // Each server is in one section only. A favourite does not appear again in its group.
        let sorted = found.sorted(by: isBefore)
        var sections = [HostSection(kind: .favourites, hosts: sorted.filter(\.isFavourite))]
        let rest = sorted.filter { !$0.isFavourite }
        let groups = Dictionary(grouping: rest) { groupName($0) }
        for name in groups.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where !name.isEmpty
        {
            sections.append(HostSection(kind: .group(name), hosts: groups[name] ?? []))
        }
        sections.append(HostSection(kind: .others, hosts: groups[""] ?? []))
        return sections.filter { !$0.hosts.isEmpty }
    }

    /// All group names, for suggestions in the editor.
    static func groupNames(in hosts: [Host]) -> [String] {
        Set(hosts.map(groupName)).subtracting([""])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func groupName(_ host: Host) -> String {
        host.group.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ host: Host, _ query: String) -> Bool {
        [host.name, host.address, host.group].contains { $0.localizedStandardContains(query) }
    }

    private static func isBefore(_ first: Host, _ second: Host) -> Bool {
        switch first.displayName.localizedStandardCompare(second.displayName) {
        case .orderedAscending: true
        case .orderedDescending: false
        // Two servers can have the same name. The address and the id keep the order stable.
        case .orderedSame: (first.address, first.id.uuidString) < (second.address, second.id.uuidString)
        }
    }

    private static func isMoreRecent(_ first: Host, _ second: Host) -> Bool {
        switch (first.lastConnectedAt, second.lastConnectedAt) {
        case (let first?, let second?) where first != second: first > second
        case (_?, nil): true
        case (nil, _?): false
        default: isBefore(first, second)
        }
    }
}

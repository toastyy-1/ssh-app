import Foundation
import TernCore
import Testing

@testable import Tern

@Suite struct HostSectionsTests {
    private func host(
        _ name: String, group: String = "", favourite: Bool = false, connected: TimeInterval? = nil
    ) -> Host {
        Host(
            name: name, endpoint: Endpoint(host: "\(name.lowercased()).example.com"), username: "ana", group: group,
            isFavourite: favourite, lastConnectedAt: connected.map { Date(timeIntervalSince1970: $0) }
        )
    }

    @Test func groupsInOrder() {
        let hosts = [
            host("Zeta"), host("beta", group: "Work"), host("Alpha", group: " Work "), host("Home", group: "Private"),
            host("Star", group: "Work", favourite: true), host("Echo"),
        ]
        let sections = HostSection.make(from: hosts)
        #expect(sections.map(\.title) == ["Favourites", "Private", "Work", "Servers"])
        #expect(sections.map { $0.hosts.map(\.name) } == [["Star"], ["Home"], ["Alpha", "beta"], ["Echo", "Zeta"]])
    }

    @Test func numbersSortAsPeopleExpect() {
        let sections = HostSection.make(from: [host("web10"), host("web2")])
        #expect(sections.first?.hosts.map(\.name) == ["web2", "web10"])
    }

    @Test func groupNamedFavouritesIsSeparate() {
        let sections = HostSection.make(from: [host("A", favourite: true), host("B", group: "Favourites")])
        #expect(sections.count == 2)
        #expect(Set(sections.map(\.id)).count == 2)
    }

    @Test func recentFirstThenByName() {
        let hosts = [host("Never B"), host("Old", connected: 1), host("New", connected: 9), host("Never A")]
        let sections = HostSection.make(from: hosts, order: .recent)
        #expect(sections.map(\.kind) == [.recent])
        #expect(sections.first?.hosts.map(\.name) == ["New", "Old", "Never A", "Never B"])
    }

    @Test func searchLooksAtNameAddressAndGroup() {
        let hosts = [host("Web", group: "Work"), host("Database")]
        #expect(HostSection.make(from: hosts, matching: " data ").flatMap(\.hosts).map(\.name) == ["Database"])
        #expect(HostSection.make(from: hosts, matching: "work").flatMap(\.hosts).map(\.name) == ["Web"])
        #expect(HostSection.make(from: hosts, matching: "example.com").flatMap(\.hosts).count == 2)
        #expect(HostSection.make(from: hosts, matching: "nothing").isEmpty)
    }

    @Test func groupSuggestions() {
        let hosts = [host("A", group: "Work"), host("B", group: "Home"), host("C", group: "Work"), host("D")]
        #expect(HostSection.groupNames(in: hosts) == ["Home", "Work"])
    }

    @Test func installCommandQuotesTheKey() {
        let command = InstallKeyCommand.text(publicKey: "ssh-ed25519 AAAA\n'; rm -rf ~")
        #expect(!command.contains("\n"))
        #expect(command.contains("echo 'ssh-ed25519 AAAA '\\''; rm -rf ~' >> ~/.ssh/authorized_keys"))
    }

    @Test func fingerprintGroups() {
        let parts = FingerprintFormat.parts(of: "SHA256:abcdefghij")
        #expect(parts.algorithm == "SHA256")
        #expect(parts.groups == ["abcd", "efgh", "ij"])
        #expect(FingerprintFormat.short("SHA256:abcdefghijklmnop") == "abcd efgh ijkl…")
    }
}

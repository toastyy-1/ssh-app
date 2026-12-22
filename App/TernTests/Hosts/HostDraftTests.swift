import Foundation
import TernCore
import Testing

@testable import Tern

@Suite struct HostDraftTests {
    private func draft(address: String, user: String = "") -> HostDraft {
        var draft = HostDraft()
        draft.address = address
        draft.username = user
        return draft
    }

    private var savedHost: Host {
        Host(
            name: "Web", endpoint: Endpoint(host: "web.example.com"), username: "ana",
            authentication: .savedPassword, group: "Work", isFavourite: true,
            startup: Host.Startup(tmuxSession: "main", command: "ls")
        )
    }

    // MARK: Address

    @Test(arguments: [
        "ssh ana@web.example.com -p 2222", "ssh -p 2222 ana@web.example.com", "ana@web.example.com:2222",
        "ssh://ana@web.example.com:2222",
    ])
    func pasteFillsAllFields(_ text: String) {
        var draft = draft(address: text)
        draft.addressChanged(from: "")
        #expect(draft.address == "web.example.com")
        #expect(draft.username == "ana")
        #expect(draft.port == "2222")
    }

    @Test func typingDoesNotMoveTheText() {
        var draft = draft(address: "ana@w")
        draft.addressChanged(from: "ana@")
        #expect(draft.address == "ana@w")
        #expect(draft.username == "")
    }

    @Test func typedAddressIsCompleteWithoutSplit() throws {
        let host = try #require(draft(address: "ana@web:2222").makeHost())
        #expect(host.endpoint == Endpoint(host: "web", port: 2222))
        #expect(host.username == "ana")
    }

    @Test func plainAddressKeepsUserAndPort() {
        var draft = draft(address: "web", user: "ana")
        draft.port = "2222"
        draft.splitAddress()
        #expect(draft.username == "ana")
        #expect(draft.port == "2222")
    }

    @Test func ipv6AddressSurvives() throws {
        var draft = draft(address: "ana@[fe80::1]:2222")
        draft.splitAddress()
        let host = try #require(draft.makeHost())
        #expect(host.endpoint == Endpoint(host: "fe80::1", port: 2222))
    }

    // MARK: Validation

    @Test func incompleteDraftIsNotValid() {
        #expect(!HostDraft().isValid)
        #expect(!draft(address: "web").isValid)
        #expect(!draft(address: "", user: "ana").isValid)
        #expect(!draft(address: "web server", user: "ana").isValid)
        #expect(draft(address: "web", user: "ana").isValid)
    }

    @Test func problemsHaveText() {
        #expect(draft(address: "").addressProblem == nil)
        #expect(draft(address: "-bad-").addressProblem != nil)
        #expect(draft(address: "münchen.de").addressProblem?.contains("xn--") == true)
        #expect(draft(address: "web", user: "-oProxy").usernameProblem != nil)
    }

    @Test(arguments: ["", "0", "65536", "22a", "-1"])
    func wrongPortIsNotValid(_ port: String) {
        var draft = draft(address: "web", user: "ana")
        draft.port = port
        #expect(draft.portProblem != nil)
        #expect(!draft.isValid)
    }

    @Test func tmuxNameIsCheckedOnlyIfUsed() {
        var draft = draft(address: "web", user: "ana")
        draft.tmuxSession = "a; rm"
        #expect(draft.isValid)
        draft.usesTmux = true
        #expect(!draft.isValid)
        draft.tmuxSession = "work"
        #expect(draft.makeHost()?.startup.tmuxSession == "work")
    }

    @Test func keySignInNeedsAKey() {
        var draft = draft(address: "web", user: "ana")
        draft.signIn = .key
        #expect(!draft.isValid)
        let id = UUID()
        draft.keyID = id
        #expect(draft.makeHost()?.authentication == .key(id))
    }

    @Test func existingHostDoesNotChangeWithoutEdit() {
        let host = savedHost
        let draft = HostDraft(host)
        #expect(draft.makeHost() == host)
        #expect(draft.passwordChange == .keep)
    }

    // MARK: Password

    @Test func changedAccountRemovesThePassword() {
        for change in [
            { $0.address = "other.example.com" }, { $0.port = "2222" }, { $0.username = "root" },
            { $0.address = "root@web.example.com" },
        ] as [(inout HostDraft) -> Void] {
            var draft = HostDraft(savedHost)
            change(&draft)
            #expect(draft.passwordChange == .remove)
            #expect(draft.makeHost()?.authentication == .askEveryTime)
        }
    }

    @Test func newPasswordIsForTheNewAccount() {
        var draft = HostDraft(savedHost)
        draft.address = "other.example.com"
        draft.password = "secret"
        #expect(draft.passwordChange == .save("secret"))
        #expect(draft.makeHost()?.authentication == .savedPassword)
    }

    @Test func otherChangesKeepThePassword() {
        var draft = HostDraft(savedHost)
        draft.name = "New name"
        draft.address = "WEB.example.com"
        #expect(draft.passwordChange == .keep)
        #expect(draft.makeHost()?.authentication == .savedPassword)
    }

    @Test func otherSignInRemovesThePassword() {
        var asks = HostDraft(savedHost)
        asks.savesPassword = false
        #expect(asks.passwordChange == .remove)
        var key = HostDraft(savedHost)
        key.signIn = .key
        key.keyID = UUID()
        #expect(key.passwordChange == .remove)
    }

    @Test func emptyPasswordIsNotSaved() {
        var draft = draft(address: "web", user: "ana")
        draft.savesPassword = true
        #expect(draft.passwordChange == .keep)
        #expect(draft.makeHost()?.authentication == .askEveryTime)
    }

    @Test func passwordIsNotUsedWithAnotherSignIn() {
        var draft = draft(address: "web", user: "ana")
        draft.password = "typed before the switch"
        #expect(draft.passwordChange == .keep)
        #expect(draft.makeHost()?.authentication == .askEveryTime)
    }

    @Test func duplicateHasNoPassword() {
        let host = savedHost
        let copy = host.duplicate(existingNames: ["Web", "Web 2"])
        #expect(copy.id != host.id)
        #expect(copy.name == "Web 3")
        #expect(copy.authentication == .askEveryTime)
        #expect(copy.endpoint == host.endpoint)
    }
}

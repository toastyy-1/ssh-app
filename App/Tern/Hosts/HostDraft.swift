import Foundation
import TernCore

/// The text and the choices in the server editor, before they become a `Host`. No UI and no storage, so tests can
/// check all rules.
nonisolated struct HostDraft: Equatable, Sendable {
    enum SignIn: String, CaseIterable, Identifiable, Sendable {
        case key, password
        var id: Self { self }
        var title: String { self == .key ? "Key" : "Password" }
    }

    /// What must happen to the password in the Keychain when the user saves.
    enum PasswordChange: Equatable, Sendable {
        case keep, remove
        case save(String)
    }

    /// The address field. It can hold `user@host:port` or a complete `ssh` command until ``splitAddress()`` runs.
    var address = ""
    var username = ""
    var port = String(Endpoint.defaultPort)
    var name = ""
    var signIn = SignIn.password
    var keyID: KeyRecord.ID?
    var savesPassword = false
    /// A new password. It is empty if the user did not type one.
    var password = ""
    var group = ""
    var tint = Host.Tint.blue
    var symbol = Host.symbols[0]
    var usesTmux = false
    var tmuxSession = HostDraft.defaultTmuxSession
    var startCommand = ""

    let original: Host?

    static let defaultTmuxSession = "tern"

    /// A new server. If the user has a key, the key is the first choice, because it is safer than a password.
    init(keys: [KeyRecord] = [], hosts: [Host] = []) {
        original = nil
        // A colour that few servers have, so that the list is easy to read without any work.
        tint = Host.Tint.allCases.min { first, second in
            hosts.count { $0.tint == first } < hosts.count { $0.tint == second }
        } ?? .blue
        if let key = keys.first {
            signIn = .key
            keyID = key.id
        }
    }

    init(_ host: Host) {
        original = host
        address = host.endpoint.host
        username = host.username
        port = String(host.endpoint.port)
        name = host.name
        group = host.group
        tint = host.tint
        symbol = host.symbol
        usesTmux = host.startup.tmuxSession != nil
        tmuxSession = host.startup.tmuxSession ?? Self.defaultTmuxSession
        startCommand = host.startup.command
        switch host.authentication {
        case .key(let id):
            signIn = .key
            keyID = id
        case .savedPassword: savesPassword = true
        case .askEveryTime: break
        }
    }

    // MARK: Address

    private var parsedAddress: HostAddressParser.Result? { HostAddressParser.parse(address) }

    /// Moves the user and the port out of the address field into their own fields.
    ///
    /// The values in the address win over the other fields, because the user typed or pasted them last.
    mutating func splitAddress() {
        guard let parsed = parsedAddress else { return }
        address = parsed.host
        if let user = parsed.username { username = user }
        if let value = parsed.port { port = String(value) }
    }

    /// Call this when the text of the address field changes. A paste fills all fields at once. Typing does not, because
    /// the text must not move while the user is typing `user@host`.
    mutating func addressChanged(from old: String) {
        let isPaste = address.count > old.count + 1
        let hasMoreThanHost = address.contains("@") || address.contains(" ") || address.contains("://")
        if isPaste, hasMoreThanHost { splitAddress() }
    }

    // MARK: Validation

    var addressProblem: String? {
        if address.trimmingCharacters(in: .whitespaces).isEmpty || parsedAddress != nil { return nil }
        if address.contains(where: { !$0.isASCII }) {
            return "Use only plain letters. An international name must start with “xn--”."
        }
        return "Enter an address such as server.example.com, 192.168.1.20 or user@server."
    }

    var usernameProblem: String? {
        username.isEmpty || HostAddressParser.isValidUsername(cleanUsername)
            ? nil : "A user name cannot contain spaces or start with a hyphen."
    }

    var portProblem: String? {
        HostAddressParser.parsePort(port) == nil ? "Enter a port from 1 to 65535. The usual port is 22." : nil
    }

    var tmuxProblem: String? {
        !usesTmux || ShellText.isValidTmuxSessionName(tmuxSession)
            ? nil : "Use only letters, numbers, “-” and “_”."
    }

    var needsKey: Bool { signIn == .key && keyID == nil }

    var isValid: Bool { makeHost() != nil }

    private var cleanUsername: String { username.trimmingCharacters(in: .whitespaces) }

    // MARK: Result

    /// True if the server or the user is not the same as before. Then a saved password belongs to a different account.
    var changesAccount: Bool {
        guard let original else { return false }
        guard let endpoint = parsedEndpoint, let user = parsedUsername else { return true }
        return endpoint.host.lowercased() != original.endpoint.host.lowercased()
            || endpoint.port != original.endpoint.port || user != original.username
    }

    /// True if there is a password in the Keychain that stays valid for this draft.
    var keepsSavedPassword: Bool {
        original?.authentication == .savedPassword && !changesAccount
    }

    var passwordChange: PasswordChange {
        let hadPassword = original?.authentication == .savedPassword
        guard signIn == .password, savesPassword else { return hadPassword ? .remove : .keep }
        if !password.isEmpty { return .save(password) }
        // A saved password must never go to a different server or user.
        return hadPassword && changesAccount ? .remove : .keep
    }

    /// The host for the vault, or nil if a value is not valid.
    func makeHost() -> Host? {
        guard let endpoint = parsedEndpoint, let user = parsedUsername, tmuxProblem == nil, !needsKey else {
            return nil
        }
        var host = original ?? Host(endpoint: endpoint, username: user)
        host.endpoint = endpoint
        host.username = user
        host.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        host.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        host.tint = tint
        host.symbol = symbol
        host.startup = Host.Startup(
            tmuxSession: usesTmux ? tmuxSession : nil,
            command: startCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        host.authentication = authentication
        return host
    }

    private var authentication: Host.Authentication {
        if signIn == .key, let keyID { return .key(keyID) }
        let hasPassword = !password.isEmpty || keepsSavedPassword
        return savesPassword && hasPassword ? .savedPassword : .askEveryTime
    }

    private var parsedEndpoint: Endpoint? {
        guard let parsed = parsedAddress, let value = parsed.port ?? HostAddressParser.parsePort(port) else {
            return nil
        }
        return Endpoint(host: parsed.host, port: value)
    }

    private var parsedUsername: String? {
        let user = parsedAddress?.username ?? cleanUsername
        return HostAddressParser.isValidUsername(user) ? user : nil
    }
}

extension Host {
    /// A copy with its own identity. A saved password does not move to the copy.
    nonisolated func duplicate(existingNames: some Collection<String>) -> Host {
        var copy = self
        copy.id = UUID()
        copy.createdAt = Date()
        copy.lastConnectedAt = nil
        copy.isFavourite = false
        if copy.authentication == .savedPassword { copy.authentication = .askEveryTime }
        var number = 2
        while existingNames.contains("\(displayName) \(number)") { number += 1 }
        copy.name = "\(displayName) \(number)"
        return copy
    }
}

import Foundation

/// A server that the user saved.
public struct Host: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// The display name. If it is empty, the UI shows the address.
    public var name: String
    public var endpoint: Endpoint
    public var username: String
    public var authentication: Authentication
    public var group: String
    public var isFavourite: Bool
    public var tint: Tint
    /// An SF Symbol name from ``Host/symbols``.
    public var symbol: String
    public var startup: Startup
    public var createdAt: Date
    public var lastConnectedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String = "",
        endpoint: Endpoint,
        username: String,
        authentication: Authentication = .askEveryTime,
        group: String = "",
        isFavourite: Bool = false,
        tint: Tint = .blue,
        symbol: String = Host.symbols[0],
        startup: Startup = Startup(),
        createdAt: Date = Date(),
        lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.username = username
        self.authentication = authentication
        self.group = group
        self.isFavourite = isFavourite
        self.tint = tint
        self.symbol = symbol
        self.startup = startup
        self.createdAt = createdAt
        self.lastConnectedAt = lastConnectedAt
    }

    public var displayName: String { name.isEmpty ? endpoint.host : name }
    /// `user@host`, or `user@host:port` if the port is not 22.
    public var address: String { "\(username)@\(endpoint.displayText)" }

    public enum Authentication: Codable, Hashable, Sendable {
        /// Use the key with this ``KeyRecord/id``.
        case key(UUID)
        /// Use the password in the Keychain for this host.
        case savedPassword
        /// Ask for the password each time and never store it.
        case askEveryTime
    }

    public enum Tint: String, Codable, CaseIterable, Sendable {
        case blue, teal, green, yellow, orange, red, pink, purple, indigo, gray
    }

    public struct Startup: Codable, Hashable, Sendable {
        /// If not nil, attach to this tmux session, or create it.
        public var tmuxSession: String?
        /// A command that the shell runs after the connection. Empty = none.
        public var command: String

        public init(tmuxSession: String? = nil, command: String = "") {
            self.tmuxSession = tmuxSession
            self.command = command
        }
    }

    public static let symbols = [
        "server.rack", "desktopcomputer", "laptopcomputer", "macmini", "cpu", "cloud", "globe", "house",
        "building.2", "network", "externaldrive", "shippingbox", "hammer", "flask", "gamecontroller", "airplane",
    ]
}

/// The network address of an SSH server.
public struct Endpoint: Codable, Hashable, Sendable {
    public static let defaultPort = 22
    /// A DNS name, an IPv4 address, or an IPv6 address without brackets. See ``HostAddressParser``.
    public var host: String
    public var port: Int

    public init(host: String, port: Int = Endpoint.defaultPort) {
        self.host = host
        self.port = port
    }

    public var displayText: String {
        if port == Self.defaultPort { return host }
        return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }
}

import Foundation

/// A separate device that holds a private key, for example a YubiKey or a Ledger.
public struct HardwareKey: Codable, Hashable, Sendable {
    /// The number that the OpenPGP card registry gave to the manufacturer.
    public var manufacturer: UInt16
    /// Eight hexadecimal digits, as `gpg --card-status` shows them.
    public var serialNumber: String

    public init(manufacturer: UInt16, serialNumber: String) {
        self.manufacturer = manufacturer
        self.serialNumber = serialNumber
    }

    private var isLedger: Bool { manufacturer == 0x2C97 }

    public var productName: String {
        if isLedger { return "Ledger" }
        return manufacturer == 0x0006 ? "YubiKey" : "Smart Card"
    }

    /// The device has a screen for the PIN, so Tern never sees it.
    public var asksForPINItself: Bool { isLedger }
    /// The OpenPGP app of Ledger works only over USB: it has neither NFC nor Bluetooth.
    public var supportsNFC: Bool { !isLedger }
}

/// Public information about a user key. The private part is in the Keychain, in the Secure Enclave or on a
/// ``HardwareKey``.
public struct KeyRecord: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// P-256 in the Secure Enclave. The private key cannot leave the device.
        case secureEnclaveP256
        case ed25519
        case ecdsaP256
        case ecdsaP384
        case ecdsaP521
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    /// One line in `authorized_keys` format, without a comment.
    public var publicKey: String
    /// `SHA256:...`, as OpenSSH shows it.
    public var fingerprint: String
    /// If true, each signature needs Face ID or the passcode, even when the app is already unlocked.
    public var confirmsEachUse: Bool
    public var createdAt: Date
    /// The device with the private key. Nil if the key is on this iPhone.
    public var hardware: HardwareKey?

    public init(
        id: UUID = UUID(), name: String, kind: Kind, publicKey: String, fingerprint: String,
        confirmsEachUse: Bool, createdAt: Date = Date(), hardware: HardwareKey? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.publicKey = publicKey
        self.fingerprint = fingerprint
        self.confirmsEachUse = confirmsEachUse
        self.createdAt = createdAt
        self.hardware = hardware
    }
}

/// A server key that the user trusts.
public struct KnownHost: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var endpoint: Endpoint
    /// `ssh-ed25519`, `ecdsa-sha2-nistp256`, ...
    public var algorithm: String
    /// One line in OpenSSH format, without a comment. This is the value that the app compares.
    public var publicKey: String
    public var fingerprint: String
    public var addedAt: Date

    public init(
        id: UUID = UUID(), endpoint: Endpoint, algorithm: String, publicKey: String, fingerprint: String,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.endpoint = endpoint
        self.algorithm = algorithm
        self.publicKey = publicKey
        self.fingerprint = fingerprint
        self.addedAt = addedAt
    }
}

/// A saved command.
public struct Snippet: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    /// The text to send. `{{name}}` is a variable, see ``SnippetTemplate``.
    public var command: String
    /// If true, the app sends Return after the command. If false, the user can edit it first.
    public var runsImmediately: Bool

    public init(id: UUID = UUID(), title: String, command: String, runsImmediately: Bool = false) {
        self.id = id
        self.title = title
        self.command = command
        self.runsImmediately = runsImmediately
    }
}

/// All data in the encrypted vault file.
public struct VaultContents: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public var version = VaultContents.currentVersion
    public var hosts: [Host] = []
    public var keys: [KeyRecord] = []
    public var knownHosts: [KnownHost] = []
    public var snippets: [Snippet] = []

    public init() {}

    public enum HostKeyStatus: Hashable, Sendable {
        case trusted
        /// There is no record for this endpoint.
        case unknown
        /// There is a record, and the key is not the same. Block the connection.
        case changed(trusted: [KnownHost])
    }

    /// Compares a key from the network with the trusted keys.
    ///
    /// A new key of a *different* type also gives `.changed`. If not, an attacker could avoid the warning with a key
    /// type that the user did not see before.
    public func status(ofHostKey publicKey: String, at endpoint: Endpoint) -> HostKeyStatus {
        let wanted = endpoint.host.lowercased()
        let known = knownHosts.filter { $0.endpoint.host.lowercased() == wanted && $0.endpoint.port == endpoint.port }
        if known.isEmpty { return .unknown }
        return known.contains { $0.publicKey == publicKey } ? .trusted : .changed(trusted: known)
    }
}

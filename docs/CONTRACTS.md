# Module contracts

These are the interfaces between work packages. Implement them exactly. If a contract is wrong, tell the lead; do not change it alone.
Everything is Swift 6 language mode with complete concurrency checking. `any` is required for existentials. Import each module that you use (`MemberImportVisibility`).

## TernCore (exists)

`Host`, `Endpoint`, `KeyRecord`, `KnownHost`, `Snippet`, `VaultContents`, `HostAddressParser`, `UntrustedText`, `PasteInspector`, `ShellText`, `SnippetTemplate`, `ByteStreamChannel`. Read the source.

## TernKeys

```swift
public enum PublicKeyText {
    /// `SHA256:<base64 without padding>` for a line `algorithm base64 [comment]`. Nil if the line is damaged.
    public static func fingerprint(of line: String) -> String?
    public static func algorithm(of line: String) -> String?
    /// Removes the comment and extra spaces.
    public static func normalized(_ line: String) -> String?
}

public enum KeyImportError: Error, Equatable, Sendable {
    case notAPrivateKey, passphraseRequired, wrongPassphrase, unsupportedAlgorithm(String), unsupportedCipher(String), damaged
}

/// A private key in memory. Ed25519 or ECDSA P-256 / P-384 / P-521.
public struct SoftwareKey: Sendable {
    public init(openSSHText: String, passphrase: String?) throws(KeyImportError)   // also reads PEM/PKCS#8 for ECDSA and Ed25519
    public static func generateEd25519() -> SoftwareKey
    public var kind: KeyRecord.Kind { get }
    public var publicKeyLine: String { get }      // no comment
    public var fingerprint: String { get }
    public var comment: String { get }
    public var storageRepresentation: Data { get }                      // for the Keychain
    public init(storageRepresentation: Data) throws(KeyImportError)     // holds its own kind
}

/// A key that can sign for SSH. It hides where the private key is.
public struct SigningKey: Sendable {
    public init(_ key: SoftwareKey)
    #if canImport(Darwin)
    /// Authenticate the key's `LAContext` first. NIOSSH signs on the network thread, and a Face ID dialog must not block it.
    public init(_ key: SecureEnclave.P256.Signing.PrivateKey)
    #endif
    public var publicKeyLine: String { get }
    /// A key on another device. `sign` returns 64 bytes for Ed25519, and `r || s` for ECDSA. It can take as long as the user needs.
    public init?(publicKeyLine: String, sign: @escaping @Sendable (_ message: [UInt8]) async throws -> [UInt8])
}
```

## TernCard

```swift
/// The app has one for USB and one for NFC.
public protocol CardTransport: Sendable {
    func transmit(_ command: [UInt8]) async throws -> [UInt8]
}

public struct OpenPGPCard: Sendable {
    public init(_ transport: any CardTransport) async throws             // throws CardError or an error of the transport
    public let identity: HardwareKey
    public func authenticationKey() async throws -> Key                  // needs no PIN
    /// Sends the PIN only if the card has this key. Nil = the device asks for the PIN itself.
    public func sign(_ message: [UInt8], with publicKeyLine: String, pin: String?) async throws -> [UInt8]
}
```

## TernSSH

```swift
public struct SSHOptions: Sendable {
    public var endpoint: Endpoint
    public var username: String
    public var connectTimeout: Duration = .seconds(15)       // TCP connection + version exchange + key exchange, without time that the user needs
    public var keepAliveInterval: Duration = .seconds(15)
    public var keepAliveMaximumMisses = 3
    public init(endpoint: Endpoint, username: String)
}

public struct PresentedHostKey: Hashable, Sendable { public let algorithm, publicKey, fingerprint: String }
public enum SSHAuthMethod: Hashable, Sendable { case publicKey, password, keyboardInteractive }
public enum SSHCredential: Sendable { case key(SigningKey), password(String), keyboardInteractive }

public struct SSHChallenge: Hashable, Sendable {
    public struct Prompt: Hashable, Sendable { public var text: String; public var isSecret: Bool }
    public var name: String; public var instruction: String; public var prompts: [Prompt]   // already cleaned with UntrustedText
}

/// Answers the questions of a connection. All functions can take as long as the user needs.
public protocol SSHConnectionDelegate: Sendable {
    /// Called one time for each connection. A re-key with another key fails without a question. Return false to stop.
    func trusts(_ key: PresentedHostKey) async -> Bool
    /// `available` is what the server accepts now. `rejected` counts the credentials that the server refused or that were only one step of several. Return nil to stop.
    func nextCredential(available: Set<SSHAuthMethod>, rejected: Int) async -> SSHCredential?
    /// Return one answer for each prompt, or nil to stop. Not called for zero prompts.
    func answers(to challenge: SSHChallenge) async -> [String]?
    func didReceiveBanner(_ text: String) async              // cleaned
}

public enum SSHError: Error, Equatable, Sendable {
    case cannotResolveHost, connectionRefused, networkUnreachable, timedOut
    case hostKeyRejected                         // the delegate said no
    case noCommonAlgorithm                       // very old or very strict server
    case authenticationFailed(available: Set<SSHAuthMethod>)   // the server refused all credentials
    case cancelled                               // the delegate returned nil, or the task was cancelled
    case connectionLost                          // network failure or missed keepalives
    case closedByServer                          // orderly disconnect
    case channelRefused                          // no PTY, no subsystem, session limit
    case protocolError(String)                   // no secrets in the text
}

public struct SSHSecurityInfo: Hashable, Sendable {
    public var keyExchange, cipher: String
    public var hostKey: PresentedHostKey
    public var isPostQuantum: Bool { get }
}

public struct TerminalSize: Hashable, Sendable { public var columns, rows: Int; public init(columns: Int, rows: Int) }

public final class SSHConnection: Sendable {
    public static func connect(_ options: SSHOptions, delegate: any SSHConnectionDelegate) async throws -> SSHConnection   // throws SSHError
    public var security: SSHSecurityInfo { get }
    /// command == nil starts the login shell. Requests a PTY with TERM=xterm-256color, COLORTERM=truecolor, LANG if set.
    public func openShell(size: TerminalSize, command: String?) async throws -> SSHShell
    /// Runs a command without a PTY. Stops with an error if the output is larger than `outputLimit`.
    public func run(_ command: String, outputLimit: Int, timeout: Duration) async throws -> CommandResult
    public func openSubsystem(_ name: String) async throws -> any ByteStreamChannel
    public func close() async
    /// Nil if `close()` was called.
    public func waitUntilClosed() async -> SSHError?
}

public struct CommandResult: Hashable, Sendable { public var standardOutput, standardError: [UInt8]; public var exitCode: Int? }

public final class SSHShell: ByteStreamChannel {          // read() gives stdout and stderr in order of arrival
    public func resize(_ size: TerminalSize) async
    public enum Exit: Hashable, Sendable { case code(Int), signal(String), unknown }
    public func waitForExit() async -> Exit
}
```

## TernSFTP

```swift
public struct RemoteFile: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case file, directory, link, other }
    public var name: String            // raw name from the server; clean it with UntrustedText before you show it
    public var path: String            // absolute; also the id
    public var kind: Kind
    public var size: UInt64?
    public var modifiedAt: Date?
    public var permissions: UInt16?    // the lower 12 bits
    public var ownerID, groupID: UInt32?
}

public enum SFTPError: Error, Equatable, Sendable {
    case notFound, permissionDenied, unsupported, notADirectory, tooLarge, connectionClosed, cancelled
    case failure(String)               // cleaned server text
    case protocolError(String), localFile(String)
}

/// Safe for concurrent use: requests can overlap on one channel.
public actor SFTPClient {
    public init(channel: any ByteStreamChannel) async throws
    public func home() async throws -> String                                  // realpath of "."
    public func list(_ path: String) async throws -> [RemoteFile]              // without "." and ".."
    public func info(_ path: String, followsLinks: Bool) async throws -> RemoteFile
    public func linkTarget(_ path: String) async throws -> String
    public func createDirectory(_ path: String) async throws
    public func rename(_ from: String, to: String) async throws                // never replaces an existing file silently
    public func delete(_ file: RemoteFile) async throws                        // recursive for directories; never follows links
    public func setPermissions(_ permissions: UInt16, at path: String) async throws
    public func read(_ path: String, limit: Int) async throws -> Data          // tooLarge if the file is larger
    public func write(_ data: Data, to path: String) async throws              // temporary file + rename, keeps permissions
    public func download(_ path: String, to local: URL, progress: @Sendable @escaping (UInt64, UInt64?) -> Void) async throws
    public func upload(_ local: URL, to path: String, progress: @Sendable @escaping (UInt64, UInt64?) -> Void) async throws
    public func close() async
}
public enum RemotePath { static func join(_:_:), parent(_:), lastComponent(_:); 
    /// A name that is safe as a local file name: no "/", no "..", not empty, not hidden by accident, at most 200 bytes.
    static func safeLocalName(_ name: String) -> String }
```

## App (all types are `@MainActor`)

```swift
@Observable final class Vault {                                   // Security/
    enum State: Equatable { case empty /* first start */, locked, unlocked, unavailable(VaultProblem) }
    enum VaultProblem: Equatable { case noPasscode, damaged, keyMissing, newerVersion, storage(String) }
    private(set) var state: State
    private(set) var contents: VaultContents                      // empty value while locked
    func create() async throws                                    // makes the key and an empty vault, then unlocks
    func unlock() async throws                                    // shows Face ID or passcode
    func lock()                                                   // drops the key and the contents
    func update(_ change: (inout VaultContents) -> Void) throws   // changes and saves atomically; throws and keeps the old value on failure
    func eraseEverything() throws                                 // vault, keychain items, downloads, preferences
}

final class CredentialStore {                                     // Security/
    init(vault: Vault)
    func createSecureEnclaveKey(name: String, confirmsEachUse: Bool) async throws -> KeyRecord   // also adds it to the vault
    func add(_ key: SoftwareKey, name: String, confirmsEachUse: Bool) async throws -> KeyRecord
    func delete(_ record: KeyRecord) throws
    func signingKey(for record: KeyRecord) async throws -> SigningKey                            // can show Face ID
    func savePassword(_ password: String, for host: Host.ID) throws
    func password(for host: Host.ID) async throws -> String?
    func deletePassword(for host: Host.ID) throws
}

@Observable final class AppLock {                                 // Security/
    init(vault: Vault, preferences: Preferences)
    private(set) var isCovered: Bool                              // true when the app is not active: show the privacy cover
    func sceneBecameActive(); func sceneBecameInactive(); func sceneEnteredBackground()
}

@Observable final class Preferences {                             // Settings/, UserDefaults, not sensitive
    var lockDelay: LockDelay            // immediately, oneMinute, fiveMinutes, fifteenMinutes
    var themeID: String; var fontSize: Double; var cursorStyle: CursorStyle; var cursorBlinks: Bool
    var scrollbackLines: Int; var allowsClipboardWrite: Bool /* default false */; var confirmsMultilinePaste: Bool /* default true */
    var hapticsEnabled: Bool; var keepsScreenOn: Bool; var checksForUpdates: Bool; var appearance: Appearance
}

@Observable final class SessionManager {                          // Sessions/
    private(set) var sessions: [TerminalSession]
    var active: TerminalSession?
    var isTerminalPresented: Bool
    init(vault: Vault, credentials: CredentialStore, preferences: Preferences)
    @discardableResult func open(_ host: Host) -> TerminalSession           // shows the terminal and connects
    @discardableResult func duplicate(_ session: TerminalSession) -> TerminalSession   // new shell on the same connection
    func close(_ session: TerminalSession); func closeAll()
    func isConnected(_ host: Host) -> Bool
    func files(for host: Host) async throws -> SFTPClient                   // reuses an open connection, or connects and asks through `question`
    var question: SessionQuestion?                                          // the UI shows it as a sheet
    func appBecameActive(); func appEnteredBackground()
}

@Observable final class TerminalSession: Identifiable {
    let id: UUID; let host: Host
    enum State: Equatable { case connecting, connected, reconnecting(attempt: Int), ended(EndReason) }
    private(set) var state: State
    private(set) var title: String                                // cleaned
    private(set) var security: SSHSecurityInfo?
    func send(_ text: String)                                     // from snippets and paste
    func reconnect(); func close()
}

/// A question from a connection. The view must call the answer function exactly once.
struct SessionQuestion: Identifiable {
    enum Kind { case trustNewHost(PresentedHostKey), hostKeyChanged(PresentedHostKey, trusted: [KnownHost]), password(isRetry: Bool), challenge(SSHChallenge) }
    let id: UUID; let host: Host; let kind: Kind
    let answer: @MainActor (Answer?) -> Void                      // nil = cancel
    enum Answer { case trust, password(String, save: Bool), responses([String]) }
}

@Observable final class UpdateChecker { … }                       // Updates/, see docs/PLAN.md section 7
```

Views get these objects from the SwiftUI environment: `@Environment(Vault.self)`, `@Environment(Preferences.self)`, `@Environment(SessionManager.self)`, `@Environment(UpdateChecker.self)`, and `@Environment(\.credentials)`.

import TernCore
import TernKeys

/// What the engine needs to know before it opens a connection.
public struct SSHOptions: Sendable {
    public var endpoint: Endpoint
    public var username: String
    /// The limit for the TCP connection, the version exchange and the key exchange together. The time in which the
    /// user decides about the host key does not count.
    public var connectTimeout: Duration = .seconds(15)
    /// The time between two keepalive messages.
    public var keepAliveInterval: Duration = .seconds(15)
    /// The connection is lost after this number of intervals without any data from the server.
    public var keepAliveMaximumMisses = 3

    public init(endpoint: Endpoint, username: String) {
        self.endpoint = endpoint
        self.username = username
    }
}

/// The key with which the server proves its identity.
public struct PresentedHostKey: Hashable, Sendable {
    /// `ssh-ed25519`, `ecdsa-sha2-nistp256`, ...
    public let algorithm: String
    /// One line in OpenSSH format, without a comment.
    public let publicKey: String
    /// `SHA256:...`, as OpenSSH shows it.
    public let fingerprint: String

    public init(algorithm: String, publicKey: String, fingerprint: String) {
        self.algorithm = algorithm
        self.publicKey = publicKey
        self.fingerprint = fingerprint
    }
}

/// A way to sign in that Tern supports.
public enum SSHAuthMethod: Hashable, Sendable {
    case publicKey, password, keyboardInteractive
}

public enum SSHCredential: Sendable {
    case key(SigningKey)
    case password(String)
    /// The server asks questions. The answers come from ``SSHConnectionDelegate/answers(to:)``.
    case keyboardInteractive

    var method: SSHAuthMethod {
        switch self {
        case .key: .publicKey
        case .password: .password
        case .keyboardInteractive: .keyboardInteractive
        }
    }
}

/// One round of questions from the server. All text is already cleaned with `UntrustedText`.
public struct SSHChallenge: Hashable, Sendable {
    public struct Prompt: Hashable, Sendable {
        public var text: String
        /// If true, the app must not show the answer on the screen.
        public var isSecret: Bool

        public init(text: String, isSecret: Bool) {
            self.text = text
            self.isSecret = isSecret
        }
    }

    public var name: String
    public var instruction: String
    public var prompts: [Prompt]

    public init(name: String, instruction: String, prompts: [Prompt]) {
        self.name = name
        self.instruction = instruction
        self.prompts = prompts
    }
}

/// Answers the questions of a connection. All functions can take as long as the user needs.
///
/// If the connection ends while a question is open, the engine cancels the task of that question and ignores the
/// answer.
public protocol SSHConnectionDelegate: Sendable {
    /// Decides about the host key of the first key exchange. Return false to stop.
    ///
    /// The engine then accepts only this key until the connection ends. It does not ask again when the server starts
    /// a new key exchange.
    func trusts(_ key: PresentedHostKey) async -> Bool

    /// Chooses the next credential. Return nil to stop.
    ///
    /// - Parameters:
    ///   - available: What the server accepts now. The engine never sends a credential of another kind.
    ///   - rejected: The number of credentials that the server refused or that were only one step of several.
    func nextCredential(available: Set<SSHAuthMethod>, rejected: Int) async -> SSHCredential?

    /// Returns one answer for each prompt, or nil to stop. The engine does not call this for zero prompts.
    func answers(to challenge: SSHChallenge) async -> [String]?

    /// Shows a message of the server. The text is cleaned.
    func didReceiveBanner(_ text: String) async
}

/// The reason why a connection or an operation ended.
public enum SSHError: Error, Equatable, Sendable {
    case cannotResolveHost, connectionRefused, networkUnreachable, timedOut
    /// The delegate did not trust the host key, or the server changed its key during the connection.
    case hostKeyRejected
    /// The server supports only algorithms that Tern does not permit.
    case noCommonAlgorithm
    /// The server refused all credentials, or it does not accept the kind of credential that the delegate chose.
    case authenticationFailed(available: Set<SSHAuthMethod>)
    /// The delegate returned nil, or the task was cancelled.
    case cancelled
    /// A network failure or missed keepalives.
    case connectionLost
    /// The server closed the connection or the channel on purpose.
    case closedByServer
    /// No PTY, no subsystem, or too many sessions.
    case channelRefused
    /// The text never contains secrets or data of the session.
    case protocolError(String)
}

/// The protection of a connection, for the session details.
public struct SSHSecurityInfo: Hashable, Sendable {
    public var keyExchange: String
    public var cipher: String
    public var hostKey: PresentedHostKey

    public init(keyExchange: String, cipher: String, hostKey: PresentedHostKey) {
        self.keyExchange = keyExchange
        self.cipher = cipher
        self.hostKey = hostKey
    }

    /// Whether recorded traffic stays secret from a future quantum computer.
    public var isPostQuantum: Bool { keyExchange == "mlkem768x25519-sha256" }
}

public struct TerminalSize: Hashable, Sendable {
    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }
}

/// The output of ``SSHConnection/run(_:outputLimit:timeout:)``.
public struct CommandResult: Hashable, Sendable {
    public var standardOutput: [UInt8]
    public var standardError: [UInt8]
    /// Nil if a signal ended the command, or if the server did not report the code.
    public var exitCode: Int?

    public init(standardOutput: [UInt8], standardError: [UInt8], exitCode: Int?) {
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.exitCode = exitCode
    }
}

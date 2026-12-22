import Foundation
import TernSSH

/// Why a session stopped, in words for the user.
nonisolated enum EndReason: Equatable, Sendable {
    /// The shell stopped. Nil = the server did not send an exit code.
    case exited(Int?)
    case killed(signal: String)
    case failed(SSHError)
    case hostKeyChanged
    case hostKeyNotSaved
    case keyMissing
    case keyUnavailable
    case invalidTmuxName
    case vaultUnavailable
    /// The user closed the session.
    case closed

    var title: String {
        switch self {
        case .exited: "Session ended"
        case .killed: "Session stopped by the server"
        case .failed(let error): Self.title(for: error)
        case .hostKeyChanged: "The server's identity changed"
        case .hostKeyNotSaved: "Could not save the server key"
        case .keyMissing: "The key does not exist"
        case .keyUnavailable: "Could not use the key"
        case .invalidTmuxName: "The tmux name is not valid"
        case .vaultUnavailable: "Tern is locked"
        case .closed: "Session closed"
        }
    }

    var explanation: String {
        switch self {
        case .exited(let code?) where code != 0: "The shell ended with code \(code)."
        case .exited: "The shell ended normally."
        case .killed(let signal): "The server ended the shell with signal \(signal)."
        case .failed(let error): Self.explanation(for: error)
        case .hostKeyChanged:
            "Tern stopped before it sent any password or key. Ask the administrator if the server was reinstalled. "
                + "If it was, remove the old key in Settings > Known Hosts and connect again."
        case .hostKeyNotSaved:
            "Tern connects only if it can remember the key of the server. Check the free space on this iPhone and try "
                + "again."
        case .keyMissing: "The key for this server was deleted. Edit the server and select a different key."
        case .keyUnavailable:
            "Face ID was cancelled, or the key is no longer on this iPhone. Try again, or select a different key."
        case .invalidTmuxName:
            "Use only letters, numbers, \"-\" and \"_\" for the tmux session name. You can change it in the server "
                + "settings."
        case .vaultUnavailable: "Unlock Tern and try again."
        case .closed: "You closed this session."
        }
    }

    /// False for a normal end, so that the UI does not show a warning for `exit`.
    var isProblem: Bool {
        switch self {
        case .exited, .closed, .failed(.cancelled): false
        default: true
        }
    }

    var symbol: String {
        switch self {
        case .exited, .closed: "checkmark.circle"
        case .hostKeyChanged: "exclamationmark.shield.fill"
        case .keyMissing, .keyUnavailable, .failed(.authenticationFailed): "key.slash"
        case .vaultUnavailable: "lock"
        case .failed(.cancelled): "xmark.circle"
        case .failed(.connectionLost), .failed(.networkUnreachable), .failed(.timedOut): "wifi.exclamationmark"
        default: "exclamationmark.triangle"
        }
    }

    private static func title(for error: SSHError) -> String {
        switch error {
        case .cannotResolveHost: "Server not found"
        case .connectionRefused: "Connection refused"
        case .networkUnreachable: "No network connection"
        case .timedOut: "The server does not answer"
        case .hostKeyRejected: "Server not trusted"
        case .noCommonAlgorithm: "No secure connection possible"
        case .authenticationFailed: "Sign-in failed"
        case .cancelled: "Cancelled"
        case .connectionLost: "Connection lost"
        case .closedByServer: "The server closed the connection"
        case .channelRefused: "The server refused a terminal"
        case .protocolError: "Unexpected answer from the server"
        }
    }

    private static func explanation(for error: SSHError) -> String {
        switch error {
        case .cannotResolveHost: "No server has this name. Check the address, or connect to your VPN first."
        case .connectionRefused:
            "The computer answers, but SSH does not run on this port. Check the port and the SSH service."
        case .networkUnreachable: "Check Wi-Fi, mobile data or your VPN, and then try again."
        case .timedOut: "The address can be wrong, the server can be off, or a firewall blocks the connection."
        case .hostKeyRejected: "You did not accept the key of this server, so Tern did not sign in."
        case .noCommonAlgorithm:
            "This server is too old for Tern's security rules. Ask the administrator to update OpenSSH to version 7.4 "
                + "or later."
        case .authenticationFailed(let available): authenticationExplanation(available)
        case .cancelled: "The connection was not completed."
        case .connectionLost: "The network connection stopped. Programs in tmux continue on the server."
        case .closedByServer: "The server ended the connection. It can be restarting, or it has too many sessions."
        case .channelRefused:
            "You are signed in, but this account may not open a terminal, or it has reached the limit for sessions."
        case .protocolError(let detail):
            detail.isEmpty ? "The server did not follow the SSH standard." : "Details: \(detail)"
        }
    }

    private static func authenticationExplanation(_ available: Set<SSHAuthMethod>) -> String {
        if available == [.publicKey] {
            return "This server accepts only keys. Add your public key to ~/.ssh/authorized_keys on the server, and "
                + "select the key in the server settings."
        }
        return "The server did not accept the user name, the password or the key."
    }
}

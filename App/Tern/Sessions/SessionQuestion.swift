import Foundation
import TernCore
import TernSSH

/// A question from a connection. The view must call the answer function exactly once. More calls have no effect.
struct SessionQuestion: Identifiable {
    enum Kind {
        case trustNewHost(PresentedHostKey)
        /// There is no answer that continues. The user must remove the old key in Settings on purpose.
        case hostKeyChanged(PresentedHostKey, trusted: [KnownHost])
        case password(isRetry: Bool)
        case challenge(SSHChallenge)
        case hardwareKey(HardwareKeyRequest)
    }

    nonisolated enum Answer: Equatable, Sendable {
        case trust
        case password(String, save: Bool)
        case responses([String])
        case signature([UInt8])
    }

    let id: UUID
    let host: Host
    let kind: Kind
    /// Nil = cancel.
    let answer: @MainActor (Answer?) -> Void
}

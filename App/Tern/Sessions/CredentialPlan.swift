import Foundation
import TernCore
import TernSSH

/// Decides which credential comes next. It has no side effects, so that unit tests can cover each case.
///
/// Rules:
/// - The method that the user selected for the server comes first.
/// - A key or a saved password goes to the server automatically at most one time. A wrong password that an app
///   repeats can lock the account.
/// - There are at most ``maximumAttempts`` attempts for one connection.
nonisolated struct CredentialPlan {
    enum Step: Equatable {
        case key(UUID)
        case savedPassword
        case askPassword(isRetry: Bool)
        case keyboardInteractive
        case stop
    }

    static let maximumAttempts = 4

    private let authentication: Host.Authentication
    private var attempts = 0
    private var usedKey = false
    private var usedSavedPassword = false
    private var passwordsSent = 0
    /// Some servers offer keyboard-interactive and then refuse it without a question. A second try has no use.
    private var isInteractiveSilent = false
    private var lastStep: Step?
    private var sawChallenge = false

    init(authentication: Host.Authentication) {
        self.authentication = authentication
    }

    mutating func next(available: Set<SSHAuthMethod>) -> Step {
        if lastStep == .keyboardInteractive, !sawChallenge { isInteractiveSilent = true }
        sawChallenge = false
        let step = attempts < Self.maximumAttempts ? choose(available) : .stop
        if step != .stop { attempts += 1 }
        lastStep = step
        return step
    }

    private mutating func choose(_ available: Set<SSHAuthMethod>) -> Step {
        let canInteract = available.contains(.keyboardInteractive) && !isInteractiveSilent
        switch authentication {
        case .key(let id) where !usedKey && available.contains(.publicKey):
            usedKey = true
            return .key(id)
        case .savedPassword where !usedSavedPassword && available.contains(.password):
            usedSavedPassword = true
            passwordsSent += 1
            return .savedPassword
        case .key, .savedPassword, .askEveryTime:
            break
        }
        // The password sheet is simpler than a server prompt, so it comes first. Two refusals can mean that the
        // server needs a second factor, which only keyboard-interactive can carry.
        if available.contains(.password), passwordsSent < 2 || !canInteract {
            passwordsSent += 1
            return .askPassword(isRetry: passwordsSent > 1)
        }
        return canInteract ? .keyboardInteractive : .stop
    }

    /// The Keychain has no password for this server. The step did not reach the server, so it does not count.
    mutating func savedPasswordWasMissing() {
        usedSavedPassword = true
        passwordsSent = max(0, passwordsSent - 1)
        attempts = max(0, attempts - 1)
    }

    /// Call this for each challenge. Returns true if the saved password may answer it without the user.
    mutating func answersWithSavedPassword(_ challenge: SSHChallenge) -> Bool {
        sawChallenge = true
        guard authentication == .savedPassword, !usedSavedPassword, Self.asksOnlyForPassword(challenge) else {
            return false
        }
        usedSavedPassword = true
        passwordsSent += 1
        return true
    }

    /// True for one secret prompt that asks for the login password. A one-time code or a password change is not one.
    static func asksOnlyForPassword(_ challenge: SSHChallenge) -> Bool {
        guard challenge.prompts.count == 1, let prompt = challenge.prompts.first, prompt.isSecret else { return false }
        let text = prompt.text.lowercased()
        let words = ["password", "passwort", "mot de passe", "contraseña"]
        let others = ["new ", "one-time", "one time", "otp", "token", "code", "verification", "again", "retype"]
        return words.contains { text.contains($0) } && !others.contains { text.contains($0) }
    }
}

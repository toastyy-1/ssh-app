import Foundation

/// Finds out what a server prompt asks for. This changes only the keyboard and AutoFill, never what Tern sends.
nonisolated enum ChallengeText {
    static func asksForCode(_ prompt: String) -> Bool {
        let text = prompt.lowercased()
        return ["code", "one-time", "one time", "otp", "token", "verification", "authenticator", "2fa"]
            .contains { text.contains($0) }
    }
}

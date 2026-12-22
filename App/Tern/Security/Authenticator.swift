import Foundation
import LocalAuthentication
import Security

nonisolated enum AuthenticationError: Error, Equatable {
    /// The user closed the dialog, or the app or iOS removed it. This is a normal result.
    case cancelled
    case noPasscode
    /// For example too many wrong attempts.
    case failed
}

/// Shows the Face ID or passcode dialog. The app uses ``SystemAuthenticator``; the unit tests use a fake.
protocol Authenticator {
    func hasPasscode() -> Bool
    func authenticate(_ context: LAContext, reason: String) async throws(AuthenticationError)
    /// Gets the permission to sign with a Secure Enclave key, so that the signature itself does not show a dialog.
    func authorizeSigning(
        _ context: LAContext, control: SecAccessControl, reason: String
    ) async throws(AuthenticationError)
}

#if targetEnvironment(simulator)

/// The simulator has no passcode and no person in front of it. A build for a real iPhone does not contain this type.
struct SystemAuthenticator: Authenticator {
    func hasPasscode() -> Bool { true }
    func authenticate(_ context: LAContext, reason: String) async throws(AuthenticationError) {}
    func authorizeSigning(
        _ context: LAContext, control: SecAccessControl, reason: String
    ) async throws(AuthenticationError) {}
}

#else

struct SystemAuthenticator: Authenticator {
    func hasPasscode() -> Bool {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return true }
        // Other errors, for example a temporary lockout, do not mean that the passcode is missing.
        return (error as? LAError)?.code != .passcodeNotSet
    }

    // The two functions below use the callback form on purpose. `LAContext` is not `Sendable`, and the async form
    // would send it away from the main actor. The callback comes on a private queue, so it must be `@Sendable`.

    func authenticate(_ context: LAContext, reason: String) async throws(AuthenticationError) {
        let error = await withCheckedContinuation { (continuation: CheckedContinuation<AuthenticationError?, Never>) in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { @Sendable success, error in
                continuation.resume(returning: Self.outcome(success, error))
            }
        }
        if let error { throw error }
    }

    func authorizeSigning(
        _ context: LAContext, control: SecAccessControl, reason: String
    ) async throws(AuthenticationError) {
        let error = await withCheckedContinuation { (continuation: CheckedContinuation<AuthenticationError?, Never>) in
            context.evaluateAccessControl(control, operation: .useKeySign, localizedReason: reason) {
                @Sendable success, error in
                continuation.resume(returning: Self.outcome(success, error))
            }
        }
        if let error { throw error }
    }

    private nonisolated static func outcome(_ success: Bool, _ error: (any Error)?) -> AuthenticationError? {
        if success { return nil }
        switch (error as? LAError)?.code {
        case .userCancel, .appCancel, .systemCancel, .invalidContext, .notInteractive: return .cancelled
        case .passcodeNotSet: return .noPasscode
        default: return .failed
        }
    }
}

#endif

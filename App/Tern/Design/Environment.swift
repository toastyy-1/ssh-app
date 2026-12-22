import SwiftUI

/// `CredentialStore` is not observable, so it needs its own key. The value is nil only in previews and in tests.
private nonisolated struct CredentialsKey: EnvironmentKey {
    static let defaultValue: CredentialStore? = nil
}

extension EnvironmentValues {
    nonisolated var credentials: CredentialStore? {
        get { self[CredentialsKey.self] }
        set { self[CredentialsKey.self] = newValue }
    }
}

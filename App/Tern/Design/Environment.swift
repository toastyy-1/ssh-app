import SwiftUI

/// `CredentialStore` is not observable, so it needs its own key. The value is nil only in previews and in tests.
private nonisolated struct CredentialsKey: EnvironmentKey {
    static let defaultValue: CredentialStore? = nil
}

/// Nil only in previews and in tests.
private nonisolated struct HardwareKeysKey: EnvironmentKey {
    static let defaultValue: HardwareKeyReader? = nil
}

extension EnvironmentValues {
    nonisolated var hardwareKeys: HardwareKeyReader? {
        get { self[HardwareKeysKey.self] }
        set { self[HardwareKeysKey.self] = newValue }
    }

    nonisolated var credentials: CredentialStore? {
        get { self[CredentialsKey.self] }
        set { self[CredentialsKey.self] = newValue }
    }
}

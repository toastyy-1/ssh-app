import UIKit

extension Vault {
    /// The vault of the real app.
    convenience init() {
        self.init(
            secrets: KeychainStore(), authenticator: SystemAuthenticator(), file: .standard,
            isProtectedDataAvailable: { UIApplication.shared.isProtectedDataAvailable },
            eraseLocalData: LocalData.erase
        )
    }
}

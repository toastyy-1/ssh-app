import Foundation

/// The only addresses that the updater uses. No address ever comes from the network.
/// `scripts/ci/test_release.py` checks that the install page uses the same ones.
nonisolated enum UpdateChannel {
    static let page = address("https://toastyy-1.github.io/ssh-app/")
    static let versionFile = address("https://toastyy-1.github.io/ssh-app/version.json")
    /// iOS reads the manifest at this address, shows its own dialog, and checks the signature of the app.
    static let install = address(
        "itms-services://?action=download-manifest&url=https%3A%2F%2Ftoastyy-1.github.io%2Fssh-app%2Fmanifest.plist"
    )

    static let responseLimit = 64 * 1024
    static let timeout: TimeInterval = 10
    static let automaticInterval: TimeInterval = 24 * 60 * 60

    private static func address(_ text: StaticString) -> URL {
        guard let url = URL(string: "\(text)") else { preconditionFailure("Not a URL: \(text)") }
        return url
    }
}

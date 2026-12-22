import Foundation
import TernCore

/// The command that adds a public key to a server. The user runs it on the server, so it must be safe to paste.
nonisolated enum InstallKeyCommand {
    static func text(publicKey: String) -> String {
        let key = UntrustedText.singleLine(publicKey, limit: 4000)
        return "mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo \(ShellText.quoted(key)) >> ~/.ssh/authorized_keys"
            + " && chmod 600 ~/.ssh/authorized_keys"
    }
}

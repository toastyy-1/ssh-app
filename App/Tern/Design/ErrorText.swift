import Foundation
import LocalAuthentication
import TernKeys
import TernSFTP
import TernSSH

/// Turns an error into one short sentence for people. Unknown errors get a general sentence, because raw error text
/// is not useful and can contain private data.
nonisolated enum ErrorText {
    /// True if the user stopped the action. Then there is nothing to tell.
    static func isCancellation(_ error: any Error) -> Bool {
        switch error {
        case is CancellationError: true
        case SFTPError.cancelled, SSHError.cancelled, VaultError.cancelled: true
        case let error as LAError: [.userCancel, .systemCancel, .appCancel].contains(error.code)
        case let error as CocoaError: error.code == .userCancelled
        default: false
        }
    }

    static func message(for error: any Error) -> String {
        switch error {
        case let error as KeyImportError: message(for: error)
        case let error as SFTPError: message(for: error)
        case let error as SSHError: message(for: error)
        case let error as LAError: message(for: error)
        case let error as CocoaError: message(for: error)
        case let error as any LocalizedError: error.errorDescription ?? general
        default: general
        }
    }

    private static let general = "Try again. If this happens again, close Tern and open it again."

    private static func message(for error: KeyImportError) -> String {
        switch error {
        case .notAPrivateKey:
            "This text is not a private key. A private key starts with “-----BEGIN” and ends with “-----”."
        case .passphraseRequired: "This key has a passphrase. Enter it to import the key."
        case .wrongPassphrase: "The passphrase is not correct."
        case .unsupportedAlgorithm(let name):
            name.lowercased().contains("rsa")
                ? "This is an RSA key. Tern supports Ed25519 and ECDSA keys, which are shorter and faster. Create a new key instead."
                : "Tern does not support this type of key. Use an Ed25519 or ECDSA key."
        case .unsupportedCipher:
            "This key is encrypted in a way that Tern does not support. Change its passphrase with ssh-keygen and try again."
        case .damaged: "This key is incomplete or damaged. Copy the complete file and try again."
        }
    }

    private static func message(for error: SFTPError) -> String {
        switch error {
        case .notFound: "This item does not exist on the server."
        case .permissionDenied: "You do not have permission to do this on the server."
        case .unsupported: "The server does not support this action."
        case .notADirectory: "This item is not a folder."
        case .tooLarge: "This file is too large."
        case .connectionClosed: "The connection closed. Try again."
        case .cancelled: "You cancelled the action."
        // The SFTP client already cleaned this text, and it is often the only useful information.
        case .failure(let text): text.isEmpty ? "The server refused this action." : text
        case .protocolError: "The server sent an answer that Tern does not understand."
        case .localFile: "Tern cannot read or write the file on this iPhone. Check the free space."
        }
    }

    private static func message(for error: SSHError) -> String {
        switch error {
        case .cannotResolveHost: "Tern cannot find this server. Check the address and your network."
        case .connectionRefused: "The server refused the connection. Check that SSH is on and that the port is correct."
        case .networkUnreachable: "Tern cannot reach this network. Check your internet or VPN connection."
        case .timedOut: "The server did not answer in time."
        case .hostKeyRejected: "The connection stopped, because the identity of the server is not trusted."
        case .noCommonAlgorithm: "The server does not support the secure algorithms that Tern needs."
        case .authenticationFailed: "The server did not accept your sign-in. Check the user, and the key or password."
        case .cancelled: "You cancelled the connection."
        case .connectionLost: "The connection was lost."
        case .closedByServer: "The server closed the connection."
        case .channelRefused: "The server does not permit this type of access."
        case .protocolError: "The server sent an answer that Tern does not understand."
        }
    }

    private static func message(for error: LAError) -> String {
        switch error.code {
        case .passcodeNotSet: "Set a passcode for this iPhone in the Settings app. Tern needs it to protect your data."
        case .biometryLockout: "Face ID is locked. Unlock your iPhone with the passcode, then try again."
        default: "Tern could not confirm that it is you. Try again."
        }
    }

    private static func message(for error: CocoaError) -> String {
        switch error.code {
        case .fileWriteOutOfSpace: "This iPhone does not have enough free space."
        case .fileNoSuchFile, .fileReadNoSuchFile: "The file does not exist any more."
        case .fileReadNoPermission, .fileWriteNoPermission: "Tern does not have permission to use this file."
        default: "Tern cannot read or write the file."
        }
    }
}

/// An error that already has text for people.
nonisolated struct MessageError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

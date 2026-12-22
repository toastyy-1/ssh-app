import CryptoKit
import Foundation
import TernCore

/// The format of `vault.tern`:
///
///     "TERN" | format version (1 byte) | nonce (12) | ciphertext | tag (16)
///
/// The first five bytes are not secret, but they are authenticated data. A change of any byte in the file thus makes
/// the file invalid.
enum VaultEnvelope {
    nonisolated enum OpenError: Error, Equatable {
        case damaged
        /// A newer version of the app made this file.
        case newerVersion
    }

    static let formatVersion: UInt8 = 1
    private static let magic = Data("TERN".utf8)
    private static let headerLength = 5

    static func seal(_ contents: VaultContents, with key: SymmetricKey) throws -> Data {
        try seal(JSONEncoder().encode(contents), with: key)
    }

    static func seal(_ plaintext: Data, with key: SymmetricKey) throws -> Data {
        let header = magic + [formatVersion]
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: header)
        // `combined` is nil only for a nonce that is not 12 bytes long.
        guard let body = box.combined else { throw CryptoKitError.incorrectParameterSize }
        return header + body
    }

    static func open(_ file: Data, with key: SymmetricKey) throws(OpenError) -> VaultContents {
        let header = Data(file.prefix(headerLength))
        guard header.count == headerLength, header.prefix(magic.count) == magic, let version = header.last else {
            throw .damaged
        }
        if version > formatVersion { throw .newerVersion }
        guard version == formatVersion else { throw .damaged }

        let plaintext: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(headerLength)))
            plaintext = try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw .damaged
        }

        // Read the version alone first. A newer app can have contents that this version cannot decode.
        struct Version: Decodable { let version: Int }
        guard let contents = try? JSONDecoder().decode(Version.self, from: plaintext) else { throw .damaged }
        if contents.version > VaultContents.currentVersion { throw .newerVersion }
        guard let contents = try? JSONDecoder().decode(VaultContents.self, from: plaintext) else { throw .damaged }
        return contents
    }
}

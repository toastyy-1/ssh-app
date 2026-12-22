import Crypto
import Foundation
import TernCore

public enum KeyImportError: Error, Equatable, Sendable {
    /// The text does not contain a private key in a format that the app knows.
    case notAPrivateKey
    case passphraseRequired
    case wrongPassphrase
    /// The associated value is a readable name, for example `RSA`.
    case unsupportedAlgorithm(String)
    case unsupportedCipher(String)
    /// The text looks like a private key, but the content is not correct.
    case damaged
}

/// A private key in memory. Ed25519 or ECDSA P-256 / P-384 / P-521.
public struct SoftwareKey: Sendable {
    enum Material: Sendable {
        case ed25519(Curve25519.Signing.PrivateKey)
        case p256(P256.Signing.PrivateKey)
        case p384(P384.Signing.PrivateKey)
        case p521(P521.Signing.PrivateKey)
    }

    let material: Material
    /// The comment in the key file, cleaned. Often `user@computer`. Empty if the format has no comment.
    public let comment: String

    init(material: Material, comment: String = "") {
        self.material = material
        self.comment = comment
    }

    /// Reads a private key file: the OpenSSH format, PKCS#8 (`PRIVATE KEY`) or SEC 1 (`EC PRIVATE KEY`).
    ///
    /// The passphrase is used only for the OpenSSH format. A key file with a passphrase needs much calculation, up to
    /// some seconds, so do not call this on the main thread.
    public init(openSSHText: String, passphrase: String?) throws(KeyImportError) {
        let block = try PrivateKeyArmor.decode(SecretBytes(utf8: openSSHText))
        self =
            switch block.format {
            case .openSSH: try OpenSSHKeyFile.parse(block.content, passphrase: passphrase)
            case .pkcs8: try PEMKeyFile.parsePKCS8(block.content)
            case .sec1: try PEMKeyFile.parseSEC1(block.content)
            }
    }

    public static func generateEd25519() -> SoftwareKey {
        SoftwareKey(material: .ed25519(Curve25519.Signing.PrivateKey()))
    }

    public var kind: KeyRecord.Kind {
        switch material {
        case .ed25519: .ed25519
        case .p256: .ecdsaP256
        case .p384: .ecdsaP384
        case .p521: .ecdsaP521
        }
    }

    /// `algorithm base64`, without a comment.
    public var publicKeyLine: String { "\(names.algorithm) \(publicKeyBlob.base64EncodedString())" }

    /// `SHA256:...`, as OpenSSH shows it.
    public var fingerprint: String { PublicKeyText.fingerprint(ofBlob: publicKeyBlob) }

    // MARK: Storage

    private static let storageVersion: UInt8 = 1

    /// The private key for the Keychain. The comment is not included.
    ///
    /// Layout: version (1 byte), type (1 byte), private key (32, 48 or 66 bytes).
    public var storageRepresentation: Data {
        // Do not wipe `secret`: it can share its memory with the key, and then the key would be gone. CryptoKit clears
        // that memory itself.
        let type: UInt8
        let secret: Data
        switch material {
        case .ed25519(let key): (type, secret) = (1, key.rawRepresentation)
        case .p256(let key): (type, secret) = (2, key.rawRepresentation)
        case .p384(let key): (type, secret) = (3, key.rawRepresentation)
        case .p521(let key): (type, secret) = (4, key.rawRepresentation)
        }
        // Reserve all memory first, because an array that grows leaves old copies behind.
        var result = Data(capacity: 2 + secret.count)
        result.append(contentsOf: [Self.storageVersion, type])
        result.append(secret)
        return result
    }

    public init(storageRepresentation: Data) throws(KeyImportError) {
        let material: Material? = storageRepresentation.withUnsafeBytes { bytes in
            guard bytes.count > 2, bytes[0] == Self.storageVersion else { return nil }
            let kind: KeyRecord.Kind
            switch bytes[1] {
            case 1: kind = .ed25519
            case 2: kind = .ecdsaP256
            case 3: kind = .ecdsaP384
            case 4: kind = .ecdsaP521
            default: return nil
            }
            return Material(kind: kind, rawPrivateKey: UnsafeRawBufferPointer(rebasing: bytes[2...]))
        }
        guard let material else { throw .damaged }
        self.init(material: material)
    }
}

// MARK: - Public key format

extension SoftwareKey {
    /// The names in the SSH public key format (RFC 5656 and RFC 8709).
    var names: (algorithm: String, curve: String?) {
        switch material {
        case .ed25519: ("ssh-ed25519", nil)
        case .p256: ("ecdsa-sha2-nistp256", "nistp256")
        case .p384: ("ecdsa-sha2-nistp384", "nistp384")
        case .p521: ("ecdsa-sha2-nistp521", "nistp521")
        }
    }

    /// The public key bytes: 32 bytes for Ed25519, the uncompressed point for ECDSA.
    var publicPoint: Data {
        switch material {
        case .ed25519(let key): key.publicKey.rawRepresentation
        case .p256(let key): key.publicKey.x963Representation
        case .p384(let key): key.publicKey.x963Representation
        case .p521(let key): key.publicKey.x963Representation
        }
    }

    var publicKeyBlob: Data {
        var blob = Data()
        func append(_ field: some Collection<UInt8>) {
            withUnsafeBytes(of: UInt32(field.count).bigEndian) { blob.append(contentsOf: $0) }
            blob.append(contentsOf: field)
        }
        append(names.algorithm.utf8)
        if let curve = names.curve { append(curve.utf8) }
        append(publicPoint)
        return blob
    }
}

extension SoftwareKey.Material {
    /// Nil if the length or the value is not valid for the key type.
    init?(kind: KeyRecord.Kind, rawPrivateKey bytes: UnsafeRawBufferPointer) {
        do {
            switch kind {
            case .ed25519: self = .ed25519(try .init(rawRepresentation: bytes))
            case .ecdsaP256: self = .p256(try .init(rawRepresentation: bytes))
            case .ecdsaP384: self = .p384(try .init(rawRepresentation: bytes))
            case .ecdsaP521: self = .p521(try .init(rawRepresentation: bytes))
            case .secureEnclaveP256: return nil
            }
        } catch {
            return nil
        }
    }
}

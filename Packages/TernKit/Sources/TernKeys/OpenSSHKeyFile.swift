import CBcryptPBKDF
import Crypto
import Foundation
import TernCore

#if canImport(CommonCrypto)
import CommonCrypto
#else
import _CryptoExtras
#endif

/// Reads the `openssh-key-v1` format. The format is in the file `PROTOCOL.key` of OpenSSH.
///
/// A key file can come from an unknown source, so each length and each value is checked.
enum OpenSSHKeyFile {
    /// A file with more rounds could stop the app for minutes. `ssh-keygen` uses 24.
    static let maximumRounds: UInt32 = 1024

    private enum Cipher: String {
        case none
        case aes256CTR = "aes256-ctr"
        case aes256GCM = "aes256-gcm@openssh.com"

        var blockSize: Int { self == .none ? 8 : 16 }
        var ivSize: Int { self == .aes256GCM ? 12 : 16 }
        var tagSize: Int { self == .aes256GCM ? 16 : 0 }
    }

    static func parse(
        _ content: borrowing SecretBytes, passphrase: String?
    ) throws(KeyImportError) -> SoftwareKey {
        try content.withBytes { (bytes) throws(KeyImportError) -> SoftwareKey in
            var reader = WireReader(bytes)
            let magic = Array("openssh-key-v1\0".utf8)
            guard let start = reader.bytes(magic.count), start.elementsEqual(magic),
                let cipherName = reader.name(), let kdfName = reader.name(), let kdfOptions = reader.string(),
                reader.uint32() == 1,  // the number of keys
                let publicBlob = reader.string(), let encrypted = reader.string()
            else { throw .damaged }

            // Check the key type first: a passphrase does not help if the app cannot use the key.
            let kind = try kind(ofPublicBlob: publicBlob)

            guard let cipher = Cipher(rawValue: cipherName) else { throw .unsupportedCipher(cipherName) }
            guard let tag = reader.bytes(cipher.tagSize), reader.isAtEnd,
                encrypted.count >= cipher.blockSize, encrypted.count % cipher.blockSize == 0
            else { throw .damaged }

            if cipher == .none {
                guard kdfName == "none", kdfOptions.isEmpty else { throw .damaged }
                return try parsePrivateSection(encrypted, kind: kind, publicBlob: publicBlob, isEncrypted: false)
            }
            guard kdfName == "bcrypt" else { throw .unsupportedCipher(kdfName) }
            guard let passphrase, !passphrase.isEmpty else { throw .passphraseRequired }
            let secret = try deriveKey(passphrase, options: kdfOptions, count: 32 + cipher.ivSize)
            let section = try secret.withBytes { (secret) throws(KeyImportError) -> SecretBytes in
                let key = UnsafeRawBufferPointer(rebasing: secret[..<32])
                let iv = UnsafeRawBufferPointer(rebasing: secret[32...])
                return cipher == .aes256GCM
                    ? try decryptGCM(encrypted, key: key, nonce: iv, tag: tag)
                    : try decryptCTR(encrypted, key: key, iv: iv)
            }
            return try section.withBytes { (section) throws(KeyImportError) -> SoftwareKey in
                try parsePrivateSection(section, kind: kind, publicBlob: publicBlob, isEncrypted: true)
            }
        }
    }

    // MARK: Content

    private static func kind(ofPublicBlob blob: UnsafeRawBufferPointer) throws(KeyImportError) -> KeyRecord.Kind {
        var reader = WireReader(blob)
        guard let algorithm = reader.name() else { throw .damaged }
        switch algorithm {
        case "ssh-ed25519": return .ed25519
        case "ecdsa-sha2-nistp256": return .ecdsaP256
        case "ecdsa-sha2-nistp384": return .ecdsaP384
        case "ecdsa-sha2-nistp521": return .ecdsaP521
        case "ssh-rsa": throw .unsupportedAlgorithm("RSA")
        case "ssh-dss": throw .unsupportedAlgorithm("DSA")
        case "sk-ssh-ed25519@openssh.com": throw .unsupportedAlgorithm("Ed25519 on a security key")
        case "sk-ecdsa-sha2-nistp256@openssh.com": throw .unsupportedAlgorithm("ECDSA on a security key")
        default: throw .unsupportedAlgorithm(algorithm)
        }
    }

    private static func parsePrivateSection(
        _ bytes: UnsafeRawBufferPointer, kind: KeyRecord.Kind, publicBlob: UnsafeRawBufferPointer, isEncrypted: Bool
    ) throws(KeyImportError) -> SoftwareKey {
        var reader = WireReader(bytes)
        // Two equal random numbers. They are different if the passphrase is wrong.
        guard let check1 = reader.uint32(), let check2 = reader.uint32() else { throw .damaged }
        guard check1 == check2 else { throw isEncrypted ? .wrongPassphrase : .damaged }

        guard let algorithm = reader.name() else { throw .damaged }
        let curve: String?
        let innerPoint: UnsafeRawBufferPointer
        let material: SoftwareKey.Material?
        if kind == .ed25519 {
            // The private field is the 32-byte key, and then the public key again.
            guard let point = reader.string(), let secret = reader.string(), secret.count == 64,
                secret[32...].elementsEqual(point)
            else { throw .damaged }
            curve = nil
            innerPoint = point
            material = .init(kind: kind, rawPrivateKey: UnsafeRawBufferPointer(rebasing: secret[..<32]))
        } else {
            guard let name = reader.name(), let point = reader.string(), let number = reader.positiveInteger()
            else { throw .damaged }
            curve = name
            innerPoint = point
            material = ecdsaMaterial(kind: kind, number: number)
        }
        guard let material, let commentBytes = reader.string(), isPadding(reader.rest) else { throw .damaged }

        let comment = UntrustedText.singleLine(String(decoding: commentBytes, as: UTF8.self))
        let key = SoftwareKey(material: material, comment: comment)
        // The file holds the public key two or three times. All must belong to the private key.
        guard PublicKeyText.names(of: key.kind) == (algorithm, curve), innerPoint.elementsEqual(key.publicPoint),
            publicBlob.elementsEqual(key.publicKeyBlob)
        else { throw .damaged }
        return key
    }

    /// CryptoKit wants a fixed length, but the file holds an integer without zeros at the start.
    private static func ecdsaMaterial(
        kind: KeyRecord.Kind, number: UnsafeRawBufferPointer
    ) -> SoftwareKey.Material? {
        let size =
            switch kind {
            case .ecdsaP384: 48
            case .ecdsaP521: 66
            default: 32
            }
        guard number.count <= size else { return nil }
        var fixed = SecretBytes(count: size)
        fixed.withMutableBytes {
            UnsafeMutableRawBufferPointer(rebasing: $0[(size - number.count)...]).copyMemory(from: number)
        }
        return fixed.withBytes { SoftwareKey.Material(kind: kind, rawPrivateKey: $0) }
    }

    /// The padding is 1, 2, 3, ... OpenSSH writes less than one block, PuTTY writes up to one full block.
    private static func isPadding(_ bytes: UnsafeRawBufferPointer) -> Bool {
        bytes.count <= 16 && bytes.enumerated().allSatisfy { $0.element == UInt8($0.offset + 1) }
    }

    // MARK: Encryption

    private static func deriveKey(
        _ passphrase: String, options: UnsafeRawBufferPointer, count: Int
    ) throws(KeyImportError) -> SecretBytes {
        var reader = WireReader(options)
        guard let salt = reader.string(), !salt.isEmpty, let rounds = reader.uint32(), reader.isAtEnd,
            (1...maximumRounds).contains(rounds)
        else { throw .damaged }
        var key = SecretBytes(count: count)
        let isDerived = SecretBytes(utf8: passphrase).withBytes { passphrase in
            key.withMutableBytes { key in
                bcryptPBKDF(passphrase: passphrase, salt: salt, rounds: rounds, key: key)
            }
        }
        guard isDerived else { throw .damaged }
        return key
    }

    /// Fills `key`. Returns false if a parameter is not valid.
    static func bcryptPBKDF(
        passphrase: UnsafeRawBufferPointer, salt: UnsafeRawBufferPointer, rounds: UInt32,
        key: UnsafeMutableRawBufferPointer
    ) -> Bool {
        guard let passphraseStart = passphrase.bindMemory(to: CChar.self).baseAddress,
            let saltStart = salt.bindMemory(to: UInt8.self).baseAddress,
            let keyStart = key.bindMemory(to: UInt8.self).baseAddress
        else { return false }
        return tern_bcrypt_pbkdf(
            passphraseStart, passphrase.count, saltStart, salt.count, keyStart, key.count, rounds
        ) { digest, bytes, length in
            let hash = SHA512.hash(data: UnsafeRawBufferPointer(start: bytes, count: length))
            hash.withUnsafeBytes { UnsafeMutableRawPointer(digest).copyMemory(from: $0.baseAddress!, byteCount: 64) }
        } == 0
    }

    private static func decryptGCM(
        _ encrypted: UnsafeRawBufferPointer, key: UnsafeRawBufferPointer, nonce: UnsafeRawBufferPointer,
        tag: UnsafeRawBufferPointer
    ) throws(KeyImportError) -> SecretBytes {
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: encrypted, tag: tag)
            var plain = try AES.GCM.open(box, using: SymmetricKey(data: key))
            return SecretBytes(moving: &plain)
        } catch {
            // The tag cannot show if the passphrase is wrong or the data is damaged. The first is much more probable.
            throw .wrongPassphrase
        }
    }

    /// CryptoKit has no AES-CTR, so this uses the library of the system.
    private static func decryptCTR(
        _ encrypted: UnsafeRawBufferPointer, key: UnsafeRawBufferPointer, iv: UnsafeRawBufferPointer
    ) throws(KeyImportError) -> SecretBytes {
        #if canImport(CommonCrypto)
        var cryptor: CCCryptorRef?
        let status = CCCryptorCreateWithMode(
            CCOperation(kCCDecrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding),
            iv.baseAddress, key.baseAddress, key.count, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &cryptor
        )
        guard status == kCCSuccess, let cryptor else { throw .damaged }
        defer { CCCryptorRelease(cryptor) }
        var plain = SecretBytes(count: encrypted.count)
        var written = 0
        let result = plain.withMutableBytes { plain in
            CCCryptorUpdate(
                cryptor, encrypted.baseAddress, encrypted.count, plain.baseAddress, plain.count, &written)
        }
        guard result == kCCSuccess, written == encrypted.count else { throw .damaged }
        return plain
        #else
        do {
            var plain = try AES._CTR.decrypt(
                encrypted, using: SymmetricKey(data: key), nonce: AES._CTR.Nonce(nonceBytes: iv)
            )
            return SecretBytes(moving: &plain)
        } catch {
            throw .damaged
        }
        #endif
    }
}

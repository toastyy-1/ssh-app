import Crypto
import Foundation
import TernCore

/// Reads the PEM formats of OpenSSL: PKCS#8 and SEC 1.
///
/// CryptoKit reads the ECDSA keys. This code finds the key type first, for a clear message, and reads Ed25519, which
/// CryptoKit does not support in PKCS#8 form.
enum PEMKeyFile {
    /// `SEQUENCE { version, SEQUENCE { algorithm, parameters }, OCTET STRING, ... }`
    static func parsePKCS8(_ content: borrowing SecretBytes) throws(KeyImportError) -> SoftwareKey {
        try content.withBytes { (bytes) throws(KeyImportError) -> SoftwareKey in
            var file = DERReader(bytes)
            guard var key = file.sequence(), file.isAtEnd, key.next(.integer) != nil,
                var algorithm = key.sequence(), let algorithmID = algorithm.next(.objectID),
                let secret = key.next(.octetString)
            else { throw .damaged }

            switch hex(algorithmID) {
            case "2b6570":
                return try parseEd25519(secret, rest: key)
            case "2a8648ce3d0201":
                guard let curveID = algorithm.next(.objectID) else {
                    throw .unsupportedAlgorithm("ECDSA with its own curve")
                }
                return try parseECDSA(bytes, curveID: curveID, sec1: secret)
            case "2a864886f70d010101", "2a864886f70d01010a": throw .unsupportedAlgorithm("RSA")
            case "2a8648ce380401": throw .unsupportedAlgorithm("DSA")
            case "2b6571": throw .unsupportedAlgorithm("Ed448")
            case "2b656e": throw .unsupportedAlgorithm("X25519")
            default: throw .unsupportedAlgorithm("unknown")
            }
        }
    }

    /// `SEQUENCE { version, OCTET STRING, [0] { curve }, [1] { BIT STRING } }`
    static func parseSEC1(_ content: borrowing SecretBytes) throws(KeyImportError) -> SoftwareKey {
        try content.withBytes { (bytes) throws(KeyImportError) -> SoftwareKey in
            var file = DERReader(bytes)
            guard var key = file.sequence(), file.isAtEnd, key.next(.integer) != nil, key.next(.octetString) != nil,
                var parameters = key.nested(.context0)
            else { throw .damaged }
            guard let curveID = parameters.next(.objectID) else {
                throw .unsupportedAlgorithm("ECDSA with its own curve")
            }
            return try parseECDSA(bytes, curveID: curveID, sec1: bytes)
        }
    }

    private static func parseECDSA(
        _ bytes: UnsafeRawBufferPointer, curveID: UnsafeRawBufferPointer, sec1: UnsafeRawBufferPointer
    ) throws(KeyImportError) -> SoftwareKey {
        let material: SoftwareKey.Material
        let compressedPoint: Data
        do {
            switch hex(curveID) {
            case "2a8648ce3d030107":
                let key = try P256.Signing.PrivateKey(derRepresentation: bytes)
                (material, compressedPoint) = (.p256(key), key.publicKey.compressedRepresentation)
            case "2b81040022":
                let key = try P384.Signing.PrivateKey(derRepresentation: bytes)
                (material, compressedPoint) = (.p384(key), key.publicKey.compressedRepresentation)
            case "2b81040023":
                let key = try P521.Signing.PrivateKey(derRepresentation: bytes)
                (material, compressedPoint) = (.p521(key), key.publicKey.compressedRepresentation)
            case "2b8104000a": throw KeyImportError.unsupportedAlgorithm("ECDSA secp256k1")
            default: throw KeyImportError.unsupportedAlgorithm("ECDSA with an unknown curve")
            }
        } catch let error as KeyImportError {
            throw error
        } catch {
            throw .damaged
        }
        let key = SoftwareKey(material: material)

        // CryptoKit ignores the public key in the file. If it does not belong to the private key, the file is damaged.
        var file = DERReader(sec1)
        guard var fields = file.sequence(), fields.next(.integer) != nil, fields.next(.octetString) != nil
        else { throw .damaged }
        _ = fields.next(.context0)
        if !fields.isAtEnd {
            guard var field = fields.nested(.context1), let bits = field.next(.bitString), bits.first == 0,
                bits.dropFirst().elementsEqual(key.publicPoint) || bits.dropFirst().elementsEqual(compressedPoint)
            else { throw .damaged }
        }
        return key
    }

    /// RFC 8410: the octet string holds another octet string with 32 bytes. Attributes and a public key can follow.
    private static func parseEd25519(
        _ secret: UnsafeRawBufferPointer, rest: DERReader
    ) throws(KeyImportError) -> SoftwareKey {
        var inner = DERReader(secret)
        var rest = rest
        guard let seed = inner.next(.octetString), inner.isAtEnd,
            let material = SoftwareKey.Material(kind: .ed25519, rawPrivateKey: seed)
        else { throw .damaged }
        let key = SoftwareKey(material: material)
        _ = rest.next(.context0)
        if !rest.isAtEnd {
            guard let bits = rest.next(.implicitContext1), rest.isAtEnd, bits.first == 0,
                bits.dropFirst().elementsEqual(key.publicPoint)
            else { throw .damaged }
        }
        return key
    }

    private static func hex(_ bytes: UnsafeRawBufferPointer) -> String {
        bytes.map { byte in (byte < 16 ? "0" : "") + String(byte, radix: 16) }.joined()
    }
}

/// Reads the few DER types that a private key file needs.
struct DERReader {
    enum Tag: UInt8 {
        case integer = 0x02
        case bitString = 0x03
        case octetString = 0x04
        case objectID = 0x06
        case sequence = 0x30
        case implicitContext1 = 0x81
        case context0 = 0xa0
        case context1 = 0xa1
    }

    private var reader: WireReader

    init(_ bytes: UnsafeRawBufferPointer) {
        reader = WireReader(bytes)
    }

    var isAtEnd: Bool { reader.isAtEnd }

    /// The content of the next element. Nil, without a change of the position, if it has a different tag or if it is
    /// longer than the data.
    mutating func next(_ tag: Tag) -> UnsafeRawBufferPointer? {
        var copy = reader
        guard copy.bytes(1)?.first == tag.rawValue, let first = copy.bytes(1)?.first else { return nil }
        var length = Int(first)
        if first >= 0x80 {
            // A key file is smaller than 64 KB, so more than two length bytes cannot be correct.
            guard first == 0x81 || first == 0x82, let bytes = copy.bytes(Int(first & 0x7f)) else { return nil }
            length = bytes.reduce(0) { $0 << 8 | Int($1) }
        }
        guard let content = copy.bytes(length) else { return nil }
        reader = copy
        return content
    }

    mutating func nested(_ tag: Tag) -> DERReader? { next(tag).map { DERReader($0) } }
    mutating func sequence() -> DERReader? { nested(.sequence) }
}

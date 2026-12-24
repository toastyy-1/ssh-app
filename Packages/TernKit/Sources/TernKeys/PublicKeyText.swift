import Crypto
import Foundation
import TernCore

/// Works on public keys in the `authorized_keys` line format: `algorithm base64 [comment]`.
public enum PublicKeyText {
    /// `SHA256:<base64 without padding>`, as `ssh-keygen -l` shows it. Nil if the line is damaged.
    public static func fingerprint(of line: String) -> String? {
        parse(line).map { fingerprint(ofBlob: $0.blob) }
    }

    /// The name of the key type. Nil if the line is damaged, or if the name and the key data do not agree.
    public static func algorithm(of line: String) -> String? {
        parse(line)?.algorithm
    }

    /// Removes the comment and extra spaces. Two lines with the same key give the same result. Nil if the line is
    /// damaged.
    public static func normalized(_ line: String) -> String? {
        parse(line).map { "\($0.algorithm) \($0.blob.base64EncodedString())" }
    }

    /// Makes the line for a public key from another source. Nil if the point is not valid for the key type.
    ///
    /// - Parameter point: 32 bytes for Ed25519, the uncompressed point for ECDSA.
    public static func line(kind: KeyRecord.Kind, point: Data) -> String? {
        do {
            switch kind {
            case .ed25519: _ = try Curve25519.Signing.PublicKey(rawRepresentation: point)
            case .ecdsaP256, .secureEnclaveP256: _ = try P256.Signing.PublicKey(x963Representation: point)
            case .ecdsaP384: _ = try P384.Signing.PublicKey(x963Representation: point)
            case .ecdsaP521: _ = try P521.Signing.PublicKey(x963Representation: point)
            }
        } catch {
            return nil
        }
        return line(ofBlob: blob(kind: kind, point: point), kind: kind)
    }

    static func line(ofBlob blob: Data, kind: KeyRecord.Kind) -> String {
        "\(names(of: kind).algorithm) \(blob.base64EncodedString())"
    }

    static func blob(kind: KeyRecord.Kind, point: Data) -> Data {
        var blob = Data()
        func append(_ field: some Collection<UInt8>) {
            withUnsafeBytes(of: UInt32(field.count).bigEndian) { blob.append(contentsOf: $0) }
            blob.append(contentsOf: field)
        }
        let names = names(of: kind)
        append(names.algorithm.utf8)
        if let curve = names.curve { append(curve.utf8) }
        append(point)
        return blob
    }

    /// The names in the SSH public key format (RFC 5656 and RFC 8709).
    static func names(of kind: KeyRecord.Kind) -> (algorithm: String, curve: String?) {
        switch kind {
        case .ed25519: ("ssh-ed25519", nil)
        case .ecdsaP256, .secureEnclaveP256: ("ecdsa-sha2-nistp256", "nistp256")
        case .ecdsaP384: ("ecdsa-sha2-nistp384", "nistp384")
        case .ecdsaP521: ("ecdsa-sha2-nistp521", "nistp521")
        }
    }

    static func fingerprint(ofBlob blob: some DataProtocol) -> String {
        let base64 = Data(SHA256.hash(data: blob)).base64EncodedString()
        return "SHA256:" + base64.prefix { $0 != "=" }
    }

    private static func parse(_ line: String) -> (algorithm: String, blob: Data)? {
        // The largest usual key (RSA 16384) needs less than 3 KB.
        guard line.utf8.count <= 16384 else { return nil }
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.contains(where: \.isNewline) else { return nil }
        let words = line.split(maxSplits: 2, omittingEmptySubsequences: true) { $0 == " " || $0 == "\t" }
        guard words.count >= 2, let blob = Data(base64Encoded: String(words[1])) else { return nil }
        let algorithm = String(words[0])
        let isComplete = blob.withUnsafeBytes { bytes in
            var reader = WireReader(bytes)
            // The blob holds the name again. If they are different, somebody changed the line.
            guard reader.name() == algorithm, !reader.isAtEnd else { return false }
            // The other fields are strings too, except in a certificate.
            while !reader.isAtEnd, !algorithm.contains("-cert-") {
                guard reader.string() != nil else { return false }
            }
            return true
        }
        return isComplete ? (algorithm, blob) : nil
    }
}

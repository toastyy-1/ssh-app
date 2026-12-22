import Crypto
import Foundation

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

import Foundation

/// Finds the `-----BEGIN ... PRIVATE KEY-----` block in a text and decodes it.
enum PrivateKeyArmor {
    /// OpenSSH itself writes less than 20 KB for its largest key.
    static let maximumSize = 64 * 1024

    enum Format {
        case openSSH, pkcs8, sec1
    }

    struct Block: ~Copyable {
        let format: Format
        let content: SecretBytes
    }

    /// Users paste keys, so line ends, spaces and text around the block do not matter. The block can also be on one
    /// line. A file can hold other blocks first, for example `EC PARAMETERS`.
    static func decode(_ text: borrowing SecretBytes) throws(KeyImportError) -> Block {
        guard text.count <= maximumSize else { throw .notAPrivateKey }
        return try text.withBytes { (text) throws(KeyImportError) -> Block in
            let begin = Array("-----BEGIN ".utf8)
            let dashes = Array("-----".utf8)
            var position = 0
            while let labelStart = find(begin, in: text, from: position)?.upperBound {
                position = labelStart
                guard let labelEnd = find(dashes, in: text, from: labelStart), labelEnd.lowerBound - labelStart <= 64
                else { continue }
                let label = String(decoding: text[labelStart..<labelEnd.lowerBound], as: UTF8.self)
                guard label.hasSuffix("PRIVATE KEY") else { continue }
                let end = Array("-----END \(label)-----".utf8)
                guard let bodyEnd = find(end, in: text, from: labelEnd.upperBound)?.lowerBound else { throw .damaged }
                let body = UnsafeRawBufferPointer(rebasing: text[labelEnd.upperBound..<bodyEnd])
                let format = try format(forLabel: label)
                // The old PEM encryption. It uses MD5, so we do not support it.
                if body.contains(UInt8(ascii: ":")), find(Array("ENCRYPTED".utf8), in: body, from: 0) != nil {
                    throw .unsupportedCipher("PEM")
                }
                guard let content = base64Decoded(body) else { throw .damaged }
                return Block(format: format, content: content)
            }
            throw .notAPrivateKey
        }
    }

    private static func format(forLabel label: String) throws(KeyImportError) -> Format {
        switch label {
        case "OPENSSH PRIVATE KEY": return .openSSH
        case "PRIVATE KEY": return .pkcs8
        case "EC PRIVATE KEY": return .sec1
        case "ENCRYPTED PRIVATE KEY": throw .unsupportedCipher("PKCS#8")
        case "RSA PRIVATE KEY": throw .unsupportedAlgorithm("RSA")
        case "DSA PRIVATE KEY": throw .unsupportedAlgorithm("DSA")
        default: throw .notAPrivateKey
        }
    }

    private static func find(_ needle: [UInt8], in text: UnsafeRawBufferPointer, from start: Int) -> Range<Int>? {
        guard start <= text.count - needle.count else { return nil }
        for index in start...(text.count - needle.count) where text[index] == needle[0] {
            if text[index..<index + needle.count].elementsEqual(needle) { return index..<index + needle.count }
        }
        return nil
    }

    /// `Data(base64Encoded:)` makes copies that we cannot clear, so we decode in our own memory. Skips white space.
    static func base64Decoded(_ text: UnsafeRawBufferPointer) -> SecretBytes? {
        var output = SecretBytes(count: text.count / 4 * 3 + 3)
        let count: Int? = output.withMutableBytes { output in
            var written = 0
            var group: UInt32 = 0
            var digits = 0
            var padding = 0
            for byte in text {
                let value: UInt32
                switch byte {
                case UInt8(ascii: "A")...UInt8(ascii: "Z"): value = UInt32(byte - UInt8(ascii: "A"))
                case UInt8(ascii: "a")...UInt8(ascii: "z"): value = UInt32(byte - UInt8(ascii: "a")) + 26
                case UInt8(ascii: "0")...UInt8(ascii: "9"): value = UInt32(byte - UInt8(ascii: "0")) + 52
                case UInt8(ascii: "+"): value = 62
                case UInt8(ascii: "/"): value = 63
                case UInt8(ascii: "="):
                    padding += 1
                    continue
                case 0x20, 0x09, 0x0a, 0x0d: continue
                default: return nil
                }
                guard padding == 0 else { return nil }
                group = group << 6 | value
                digits += 1
                if digits % 4 == 0 {
                    output[written] = UInt8(truncatingIfNeeded: group >> 16)
                    output[written + 1] = UInt8(truncatingIfNeeded: group >> 8)
                    output[written + 2] = UInt8(truncatingIfNeeded: group)
                    written += 3
                    group = 0
                }
            }
            // The last group has 2, 3 or 4 digits. The bits that carry no data must be zero.
            switch (digits % 4, padding) {
            case (0, 0): break
            case (2, 2) where group & 0xf == 0:
                output[written] = UInt8(truncatingIfNeeded: group >> 4)
                written += 1
            case (3, 1) where group & 0x3 == 0:
                output[written] = UInt8(truncatingIfNeeded: group >> 10)
                output[written + 1] = UInt8(truncatingIfNeeded: group >> 2)
                written += 2
            default: return nil
            }
            return written
        }
        guard let count, count > 0 else { return nil }
        output.shrink(to: count)
        return output
    }
}

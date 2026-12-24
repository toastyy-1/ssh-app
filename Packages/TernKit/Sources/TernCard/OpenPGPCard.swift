import Crypto
import Foundation
import TernCore
import TernKeys

/// The OpenPGP application of a YubiKey, a Ledger or another smart card (OpenPGP card specification 3.4).
///
/// Tern uses only the authentication key. It never writes to the card.
public struct OpenPGPCard: Sendable {
    /// The start of the application identifier. It is the same for all cards.
    public static let applicationID: [UInt8] = [0xD2, 0x76, 0x00, 0x01, 0x24, 0x01]
    /// The specification sets this minimum for the user PIN.
    public static let minimumPINLength = 6

    /// The authentication key of the card.
    public struct Key: Equatable, Sendable {
        public let kind: KeyRecord.Kind
        /// `algorithm base64`, without a comment.
        public let publicKeyLine: String
    }

    /// Which card this is.
    public let identity: HardwareKey

    private let channel: CardChannel
    /// The "application related data" of the card.
    private let properties: [UInt8]

    /// Opens the OpenPGP application of the card.
    public init(_ transport: any CardTransport) async throws {
        channel = CardChannel(transport: transport)
        guard try await channel.send(0xA4, 0x04, 0x00, Self.applicationID, answers: true).status == 0x9000 else {
            throw CardError.noOpenPGP
        }
        properties = try await channel.send(0xCA, 0x00, 0x6E, answers: true).accepted()
        // Bytes 8 and 9 are the manufacturer, and the next four are the serial number.
        guard let id = CardData.value(of: 0x4F, in: properties[...]).map(Array.init), id.count == 16 else {
            throw CardError.damagedAnswer
        }
        identity = HardwareKey(
            manufacturer: UInt16(id[8]) << 8 | UInt16(id[9]),
            serialNumber: id[10..<14].map { String(format: "%02X", $0) }.joined())
    }

    /// Reads the public part of the authentication key. This needs no PIN.
    public func authenticationKey() async throws -> Key {
        guard let attributes = CardData.value(of: 0xC3, in: properties[...]) else { throw CardError.damagedAnswer }
        let kind = try Self.kind(ofAttributes: Array(attributes))
        let answer = try await channel.send(0x47, 0x81, 0x00, [0xA4, 0x00], answers: true)
        // 6A88 is the standard answer for an empty place, but cards also use other codes.
        guard answer.status == 0x9000 else { throw CardError.noAuthenticationKey }
        guard var point = CardData.value(of: 0x86, in: answer.data[...]) else { throw CardError.noAuthenticationKey }
        // GnuPG marks an Ed25519 point with this byte, and some cards keep it.
        if kind == .ed25519, point.count == 33, point.first == 0x40 { point = point.dropFirst() }
        guard let line = PublicKeyText.line(kind: kind, point: Data(point)) else { throw CardError.damagedAnswer }
        return Key(kind: kind, publicKeyLine: line)
    }

    /// Signs with the authentication key.
    ///
    /// - Parameters:
    ///   - publicKeyLine: The key that must sign. If the card has another key, this throws `differentKey` before it
    ///     sends the PIN, because a wrong PIN uses up an attempt.
    ///   - pin: Nil if the user enters or confirms the PIN on the device, see ``HardwareKey/asksForPINItself``.
    /// - Returns: 64 bytes for Ed25519, `r || s` for ECDSA.
    public func sign(_ message: [UInt8], with publicKeyLine: String, pin: String?) async throws -> [UInt8] {
        let key = try await authenticationKey()
        guard key.publicKeyLine == publicKeyLine else { throw CardError.differentKey }
        try await verify(pin)

        let input: [UInt8]
        let size: Int
        switch key.kind {
        case .ed25519: (input, size) = (message, 32)  // The card calculates the hash.
        case .ecdsaP256: (input, size) = (Array(SHA256.hash(data: message)), 32)
        case .ecdsaP384: (input, size) = (Array(SHA384.hash(data: message)), 48)
        case .ecdsaP521: (input, size) = (Array(SHA512.hash(data: message)), 66)
        case .secureEnclaveP256: throw CardError.unsupportedKey("Secure Enclave")
        }
        let answer = try await channel.send(0x88, 0x00, 0x00, input, answers: true)
        switch answer.status {
        case 0x9000: break
        // The codes for a missing touch and for a refusal on the screen.
        case 0x6985, 0x6982, 0x6600, 0x6601: throw CardError.notConfirmed
        default: throw CardError.refused(answer.status)
        }
        if answer.data.count == 2 * size { return answer.data }
        // Before version 3.1, the Ledger app puts a zero in front of each half.
        if answer.data.count == 2 * (size + 1), answer.data[0] == 0, answer.data[size + 1] == 0 {
            return Array(answer.data[1...size] + answer.data[(size + 2)...])
        }
        throw CardError.damagedAnswer
    }

    // MARK: PIN

    /// The number of the user PIN for all functions except signatures of documents.
    private static let userPIN: UInt8 = 0x82

    private func verify(_ pin: String?) async throws {
        guard let pin else {
            // Ledger: this class byte means "ask on the device".
            let answer = try await channel.send(class: 0xEF, 0x20, 0x00, Self.userPIN, answers: true)
            switch answer.status {
            case 0x9000: return
            case 0x6983: throw CardError.pinBlocked
            case 0x63C0...0x63CF: throw CardError.wrongPIN(attemptsLeft: Int(answer.status & 0xF))
            default: throw CardError.notConfirmed
            }
        }
        if attemptsLeft(in: properties) == 0 { throw CardError.pinBlocked }
        // F9 describes how to derive the value. A card without this function refuses the command.
        let derivation = try await channel.send(0xCA, 0x00, 0xF9, answers: true)
        if derivation.status == 0x9000,
            let method = CardData.value(of: 0x81, in: derivation.data[...]), method.contains(where: { $0 != 0 })
        {
            throw CardError.derivedPIN
        }
        let answer = try await channel.send(0x20, 0x00, Self.userPIN, Array(pin.utf8), answers: false)
        switch answer.status {
        case 0x9000: return
        case 0x6983: throw CardError.pinBlocked
        case 0x63C0: throw CardError.pinBlocked
        case 0x63C1...0x63CF: throw CardError.wrongPIN(attemptsLeft: Int(answer.status & 0xF))
        case 0x6982, 0x6A80, 0x6700:
            let now = try await channel.send(0xCA, 0x00, 0x6E, answers: true).accepted()
            let left = attemptsLeft(in: now)
            throw left == 0 ? CardError.pinBlocked : .wrongPIN(attemptsLeft: left)
        default: throw CardError.refused(answer.status)
        }
    }

    /// The fifth byte of the PIN status counts the attempts that are left for the user PIN.
    private func attemptsLeft(in properties: [UInt8]) -> Int? {
        guard let status = CardData.value(of: 0xC4, in: properties[...]), status.count >= 7 else { return nil }
        return Int(status[status.startIndex + 4])
    }

    // MARK: Key type

    /// The first byte is the algorithm. For elliptic curves, the object identifier of the curve follows.
    private static func kind(ofAttributes attributes: [UInt8]) throws(CardError) -> KeyRecord.Kind {
        guard let algorithm = attributes.first else { throw .damagedAnswer }
        var curve = Array(attributes.dropFirst())
        // The last byte can be the import format, which is not a part of the identifier.
        if curve.last == 0xFF || curve.last == 0x00 { curve.removeLast() }
        switch (algorithm, curve) {
        case (0x01, _): throw .unsupportedKey("RSA")
        case (0x16, [0x2B, 0x06, 0x01, 0x04, 0x01, 0xDA, 0x47, 0x0F, 0x01]), (0x16, [0x2B, 0x65, 0x70]): return .ed25519
        case (0x13, [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]): return .ecdsaP256
        case (0x13, [0x2B, 0x81, 0x04, 0x00, 0x22]): return .ecdsaP384
        case (0x13, [0x2B, 0x81, 0x04, 0x00, 0x23]): return .ecdsaP521
        default: throw .unsupportedKey("")
        }
    }
}

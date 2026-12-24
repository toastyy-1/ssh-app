import Crypto
import Foundation
import TernCore
import TernKeys
import Testing

@testable import TernCard

struct OpenPGPCardTests {
    private static let ed25519 = Curve25519.Signing.PrivateKey()
    private static let p256 = P256.Signing.PrivateKey()
    private static let p384 = P384.Signing.PrivateKey()
    private static let p521 = P521.Signing.PrivateKey()
    private static let kinds: [KeyRecord.Kind] = [.ed25519, .ecdsaP256, .ecdsaP384, .ecdsaP521]

    private static func key(_ kind: KeyRecord.Kind) -> FakeCard.Private {
        switch kind {
        case .ed25519: .ed25519(ed25519)
        case .ecdsaP384: .p384(p384)
        case .ecdsaP521: .p521(p521)
        default: .p256(p256)
        }
    }

    private static func isValid(_ signature: [UInt8], of message: [UInt8], _ kind: KeyRecord.Kind) throws -> Bool {
        switch kind {
        case .ed25519: ed25519.publicKey.isValidSignature(signature, for: message)
        case .ecdsaP384: p384.publicKey.isValidSignature(try .init(rawRepresentation: signature), for: message)
        case .ecdsaP521: p521.publicKey.isValidSignature(try .init(rawRepresentation: signature), for: message)
        default: p256.publicKey.isValidSignature(try .init(rawRepresentation: signature), for: message)
        }
    }

    /// Opens the card and signs with its own key.
    @discardableResult
    private func sign(_ card: FakeCard, pin: String? = "123456", message: [UInt8] = [1, 2, 3]) async throws -> [UInt8] {
        let session = try await OpenPGPCard(card)
        let key = try await session.authenticationKey()
        return try await session.sign(message, with: key.publicKeyLine, pin: pin)
    }

    @Test(arguments: kinds)
    func signsWithEachKind(_ kind: KeyRecord.Kind) async throws {
        // The second message needs more than one command, and the small parts need more than one answer.
        for (length, part) in [(150, 256), (700, 256), (150, 20)] {
            let card = FakeCard(Self.key(kind)) { $0.partSize = part }
            let message = (0..<length).map { UInt8(truncatingIfNeeded: $0) }
            let session = try await OpenPGPCard(card)
            let key = try await session.authenticationKey()
            #expect(key.kind == kind)
            let signature = try await session.sign(message, with: key.publicKeyLine, pin: "123456")
            #expect(try Self.isValid(signature, of: message, kind))
        }
    }

    @Test func publicKeyIsTheSameAsForASoftwareKey() async throws {
        let key = SoftwareKey.generateEd25519()
        let secret = try Curve25519.Signing.PrivateKey(rawRepresentation: key.storageRepresentation.dropFirst(2))
        for prefix in [false, true] {
            let card = FakeCard(.ed25519(secret)) { $0.addsPointPrefix = prefix }
            #expect(try await OpenPGPCard(card).authenticationKey().publicKeyLine == key.publicKeyLine)
        }
    }

    @Test func identity() async throws {
        let key = try await OpenPGPCard(FakeCard(Self.key(.ed25519))).identity
        #expect(key == HardwareKey(manufacturer: 6, serialNumber: "1234ABCD"))
        #expect(key.productName == "YubiKey" && key.supportsNFC && !key.asksForPINItself)
        let ledger = try await OpenPGPCard(FakeCard(nil) { $0.manufacturer = [0x2C, 0x97] }).identity
        #expect(ledger.productName == "Ledger" && !ledger.supportsNFC && ledger.asksForPINItself)
    }

    @Test(arguments: [KeyRecord.Kind.ecdsaP256, .ecdsaP384, .ecdsaP521])
    func readsTheOldSignatureFormatOfLedger(_ kind: KeyRecord.Kind) async throws {
        let card = FakeCard(Self.key(kind)) { ($0.addsZeros, $0.screenAnswer) = (true, 0x9000) }
        #expect(try Self.isValid(await sign(card, pin: nil), of: [1, 2, 3], kind))
        // Tern did not send a PIN.
        #expect(card.commands.filter { $0[1] == 0x20 } == [[0xEF, 0x20, 0x00, 0x82, 0x00]])
    }

    @Test(arguments: [
        (0x63C2, CardError.wrongPIN(attemptsLeft: 2)), (0x6983, .pinBlocked), (0x6985, .notConfirmed),
    ] as [(UInt16, CardError)])
    func pinOnTheDevice(_ status: UInt16, _ error: CardError) async {
        let card = FakeCard(Self.key(.ed25519)) { $0.screenAnswer = status }
        await #expect(throws: error) { try await sign(card, pin: nil) }
    }

    @Test(arguments: [false, true])
    func wrongPINCountsDownAndBlocks(_ hidesAttempts: Bool) async {
        let card = FakeCard(Self.key(.ed25519)) { $0.hidesAttempts = hidesAttempts }
        await #expect(throws: CardError.wrongPIN(attemptsLeft: 2)) { try await sign(card, pin: "000000") }
        await #expect(throws: CardError.wrongPIN(attemptsLeft: 1)) { try await sign(card, pin: "000000") }
        await #expect(throws: CardError.pinBlocked) { try await sign(card, pin: "000000") }
        await #expect(throws: CardError.pinBlocked) { try await sign(card) }
    }

    @Test func anotherCardDoesNotGetThePIN() async throws {
        let card = FakeCard(Self.key(.ed25519))
        let session = try await OpenPGPCard(card)
        let other = SoftwareKey.generateEd25519().publicKeyLine
        await #expect(throws: CardError.differentKey) { try await session.sign([1], with: other, pin: "123456") }
        #expect(!card.pinWasSent)
    }

    @Test func derivedPINUsesUpNoAttempt() async {
        let card = FakeCard(Self.key(.ed25519)) { $0.derivesPIN = true }
        await #expect(throws: CardError.derivedPIN) { try await sign(card) }
        #expect(!card.pinWasSent)
    }

    @Test func noTouch() async {
        let card = FakeCard(Self.key(.ed25519)) { $0.refusal = 0x6982 }
        await #expect(throws: CardError.notConfirmed) { try await sign(card) }
    }

    @Test func cardsThatCannotSign() async {
        await #expect(throws: CardError.noOpenPGP) {
            try await sign(FakeCard(nil) { $0.hasApplication = false })
        }
        await #expect(throws: CardError.noAuthenticationKey) { try await sign(FakeCard(nil)) }
        await #expect(throws: CardError.unsupportedKey("RSA")) {
            try await sign(FakeCard(nil) { $0.attributes = [0x01, 0x08, 0x00, 0x00, 0x11, 0x00] })
        }
        await #expect(throws: CardError.unsupportedKey("")) {
            try await sign(FakeCard(nil) { $0.attributes = [0x13, 0x2B, 0x81, 0x04, 0x00, 0x0A] })
        }
    }

    // MARK: Damaged answers

    private struct Constant: CardTransport {
        let answer: [UInt8]
        func transmit(_ command: [UInt8]) async throws -> [UInt8] { answer }
    }

    @Test(arguments: [[], [0x90], [0x90, 0x00], [0x61, 0x00], [0x6E, 0x7F, 0x90, 0x00], [1, 2, 3, 0x61, 0x05]] as [[UInt8]])
    func damagedAnswers(_ answer: [UInt8]) async {
        await #expect(throws: CardError.damagedAnswer) { try await OpenPGPCard(Constant(answer: answer)) }
    }

    @Test func damagedDataHasNoValue() {
        let good: [UInt8] = [0x6E, 0x06, 0x73, 0x04, 0xC4, 0x02, 0x01, 0x02]
        #expect(CardData.value(of: 0xC4, in: good[...]) == [1, 2])
        #expect(CardData.value(of: 0xC5, in: good[...]) == nil)
        for count in 0..<good.count { #expect(CardData.value(of: 0xC4, in: good.prefix(count)) == nil) }
        #expect(CardData.value(of: 0xC4, in: [0xC4, 0x84, 1, 1, 1, 1]) == nil)
        #expect(CardData.value(of: 0xC4, in: [0xC4, 0x80, 1]) == nil)
    }

    @Test func randomDataDoesNotCrash() {
        for _ in 0..<20_000 {
            let bytes = (0..<Int.random(in: 0...40)).map { _ in UInt8.random(in: 0...255) }
            _ = CardData.value(of: 0xC4, in: bytes[...])
        }
    }

    /// A vault from before this version has no `hardware`.
    @Test func oldKeyRecordsStillOpen() throws {
        var record = KeyRecord(
            name: "a", kind: .ed25519, publicKey: "b", fingerprint: "c", confirmsEachUse: false,
            createdAt: Date(timeIntervalSince1970: 0))
        let old = try JSONEncoder().encode(record)
        #expect(!String(decoding: old, as: UTF8.self).contains("hardware"))
        #expect(try JSONDecoder().decode(KeyRecord.self, from: old) == record)
        record.hardware = HardwareKey(manufacturer: 6, serialNumber: "1")
        #expect(try JSONDecoder().decode(KeyRecord.self, from: JSONEncoder().encode(record)) == record)
    }
}

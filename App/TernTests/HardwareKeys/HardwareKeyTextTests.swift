import Foundation
import TernCard
import TernCore
import Testing

@testable import Tern

struct HardwareKeyTextTests {
    nonisolated static let errors: [any Error] =
        [
            CardError.noOpenPGP, .noAuthenticationKey, .unsupportedKey("RSA"), .unsupportedKey(""), .differentKey,
            .wrongPIN(attemptsLeft: 2), .wrongPIN(attemptsLeft: nil), .pinBlocked, .derivedPIN, .notConfirmed,
            .refused(0x6F00), .damagedAnswer,
        ]
        + ([.nothingConnected, .nfcUnavailable, .connectionLost, .timedOut] as [HardwareKeyError])

    @Test(arguments: errors.indices) func errorsHaveTextForPeople(_ index: Int) {
        let text = ErrorText.message(for: Self.errors[index])
        #expect(text.hasSuffix(".") || text.hasSuffix(")."))
        #expect(!text.contains("Error") && !text.contains("close Tern"))
        #expect(!ErrorText.isCancellation(Self.errors[index]))
    }

    @Test func cancelShowsNothing() {
        #expect(ErrorText.isCancellation(HardwareKeyError.cancelled))
    }

    @Test func titles() {
        var key = KeyRecord(name: "a", kind: .ed25519, publicKey: "", fingerprint: "", confirmsEachUse: false)
        #expect(key.title == "Ed25519" && !key.isInHardware)
        key.hardware = HardwareKey(manufacturer: 6, serialNumber: "12345678")
        #expect(key.title == "YubiKey, Ed25519" && key.isInHardware)
    }

    /// iOS lets the app use only the card applications in this list.
    @Test func infoPlistNamesTheCardApplication() {
        let list = Bundle.main.object(
            forInfoDictionaryKey: "com.apple.developer.nfc.readersession.iso7816.select-identifiers")
        let expected = OpenPGPCard.applicationID.map { String(format: "%02X", $0) }.joined()
        #expect(list as? [String] == [expected])
        #expect(Bundle.main.object(forInfoDictionaryKey: "NFCReaderUsageDescription") != nil)
    }
}

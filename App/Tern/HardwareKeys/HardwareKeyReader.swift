import Foundation
import TernCard
import TernCore

/// How the security key talks to this iPhone.
nonisolated enum CardConnection: String, CaseIterable, Identifiable, Sendable {
    case nfc, cable
    var id: Self { self }
}

/// What Tern reads from a security key that the user adds.
nonisolated struct FoundHardwareKey: Equatable, Sendable {
    var hardware: HardwareKey
    var kind: KeyRecord.Kind
    var publicKey: String
}

nonisolated enum HardwareKeyError: Error, Equatable {
    /// Nothing is connected to the USB-C port.
    case nothingConnected
    case nfcUnavailable
    /// The user pulled the key out or moved it away.
    case connectionLost
    /// The user did not hold a key near the iPhone.
    case timedOut
    case cancelled
}

/// Uses the security keys of the user. Unit tests use a simple version without hardware.
protocol HardwareKeyReading: AnyObject {
    var canUseNFC: Bool { get }
    /// Reads the public key. This needs no PIN.
    func readKey(over connection: CardConnection) async throws -> FoundHardwareKey
    /// - Parameter pin: Nil if the device asks for the PIN itself.
    func sign(_ message: [UInt8], with key: KeyRecord, pin: String?, over connection: CardConnection) async throws
        -> [UInt8]
}

final class HardwareKeyReader: HardwareKeyReading {
    private let cable = CableCardReader()
    private let nfc: NFCCardReader

    init(prompts: PromptCoordinator) {
        nfc = NFCCardReader(prompts: prompts)
    }

    var canUseNFC: Bool { nfc.isAvailable }

    func readKey(over connection: CardConnection) async throws -> FoundHardwareKey {
        try await use(connection) { card in
            let key = try await card.authenticationKey()
            return FoundHardwareKey(hardware: card.identity, kind: key.kind, publicKey: key.publicKeyLine)
        }
    }

    func sign(
        _ message: [UInt8], with key: KeyRecord, pin: String?, over connection: CardConnection
    ) async throws -> [UInt8] {
        let publicKey = key.publicKey
        return try await use(connection) { try await $0.sign(message, with: publicKey, pin: pin) }
    }

    private func use<Result: Sendable>(
        _ connection: CardConnection, _ work: @escaping @Sendable (OpenPGPCard) async throws -> Result
    ) async throws -> Result {
        switch connection {
        case .cable: try await cable.use(work)
        case .nfc: try await nfc.use(work)
        }
    }
}

@preconcurrency import CryptoTokenKit
import Foundation
import TernCard

/// Security keys on the USB-C port. iOS has a driver for all smart card readers with the USB standard "CCID", and a
/// YubiKey and the OpenPGP app of a Ledger are such readers.
///
/// iOS gives access only to an app with the entitlement `com.apple.security.smartcard`.
nonisolated struct CableCardReader {
    /// iOS needs a moment to find a key after the user connects it.
    private static let searchTime = Duration.seconds(3)

    @concurrent
    func use<Result: Sendable>(_ work: @Sendable (OpenPGPCard) async throws -> Result) async throws -> Result {
        // Without the entitlement there is no manager.
        guard let manager = TKSmartCardSlotManager.default else { throw HardwareKeyError.nothingConnected }
        let end = ContinuousClock.now + Self.searchTime
        var problem: any Error = HardwareKeyError.nothingConnected
        repeat {
            // More than one card can be connected, for example with a USB hub. Use the first one that fits.
            for name in manager.slotNames {
                guard let slot = await manager.getSlot(withName: name), let card = slot.makeSmartCard() else { continue }
                do {
                    return try await Self.use(card, work)
                } catch let error as CardError where error == .noOpenPGP || error == .differentKey {
                    problem = error
                }
            }
            if problem is CardError { throw problem }
            try await Task.sleep(for: .milliseconds(300))
        } while ContinuousClock.now < end
        throw problem
    }

    private static func use<Result: Sendable>(
        _ card: TKSmartCard, _ work: @Sendable (OpenPGPCard) async throws -> Result
    ) async throws -> Result {
        guard (try? await card.beginSession()) == true else { throw HardwareKeyError.connectionLost }
        defer { card.endSession() }
        try Task.checkCancellation()
        return try await work(OpenPGPCard(CableCard(card: card)))
    }
}

/// `TKSmartCard` puts all commands in a queue of its own, so more than one thread can use it.
private nonisolated struct CableCard: CardTransport, @unchecked Sendable {
    let card: TKSmartCard

    func transmit(_ command: [UInt8]) async throws -> [UInt8] {
        do {
            return Array(try await card.transmit(Data(command)))
        } catch {
            throw HardwareKeyError.connectionLost
        }
    }
}

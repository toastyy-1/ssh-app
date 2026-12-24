@preconcurrency import CoreNFC
import Foundation
import TernCard

/// Security keys that the user holds near the iPhone. iOS shows its own sheet during this time.
final class NFCCardReader {
    /// iOS refuses a new sheet while the last one disappears (`NFCReaderError` 202).
    private static let pause = Duration.seconds(2)

    private let prompts: PromptCoordinator
    private var lastEnd: ContinuousClock.Instant?

    init(prompts: PromptCoordinator) {
        self.prompts = prompts
    }

    var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    func use<Result: Sendable>(_ work: @Sendable (OpenPGPCard) async throws -> Result) async throws -> Result {
        guard isAvailable else { throw HardwareKeyError.nfcUnavailable }
        // The sheet makes the app inactive, as Face ID does.
        return try await prompts.duringSystemSheet {
            if let lastEnd { try await Task.sleep(until: lastEnd + Self.pause, clock: .continuous) }
            return try await self.showSheet(work)
        }
    }

    private func showSheet<Result: Sendable>(
        _ work: @Sendable (OpenPGPCard) async throws -> Result
    ) async throws -> Result {
        let listener = NFCListener()
        guard let session = NFCTagReaderSession(pollingOption: .iso14443, delegate: listener, queue: .main) else {
            throw HardwareKeyError.nfcUnavailable
        }
        defer { lastEnd = .now }
        session.alertMessage = "Hold your security key near the top of this iPhone."
        session.begin()
        do {
            // If the task is cancelled, the stream ends.
            var events = listener.events.makeAsyncIterator()
            guard let event = await events.next() else { throw HardwareKeyError.cancelled }
            switch event {
            case .ended(let error): throw error
            case .found(let card):
                try await card.connect()
                let result = try await work(OpenPGPCard(card))
                session.alertMessage = "Done. You can move the key away."
                session.invalidate()
                return result
            }
        } catch {
            if ErrorText.isCancellation(error) {
                session.invalidate()
            } else {
                session.invalidate(errorMessage: ErrorText.message(for: error))
            }
            throw error
        }
    }
}

/// `NFCTagReaderSession` does its work on its own queue, so more than one thread can use it.
private nonisolated struct NFCCard: CardTransport, @unchecked Sendable {
    let session: NFCTagReaderSession
    let tag: any NFCISO7816Tag

    func connect() async throws {
        do { try await session.connect(to: .iso7816(tag)) } catch { throw HardwareKeyError.connectionLost }
    }

    func transmit(_ command: [UInt8]) async throws -> [UInt8] {
        guard let command = NFCISO7816APDU(data: Data(command)) else { throw CardError.damagedAnswer }
        do {
            let (data, first, second) = try await tag.sendCommand(apdu: command)
            return Array(data) + [first, second]
        } catch {
            throw HardwareKeyError.connectionLost
        }
    }
}

/// Turns the calls of CoreNFC into events.
private nonisolated final class NFCListener: NSObject, NFCTagReaderSessionDelegate, Sendable {
    enum Event: Sendable {
        case found(NFCCard)
        case ended(HardwareKeyError)
    }

    let events: AsyncStream<Event>
    private let sender: AsyncStream<Event>.Continuation

    override init() {
        (events, sender) = AsyncStream.makeStream(of: Event.self)
        super.init()
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        for case .iso7816(let tag) in tags {
            sender.yield(.found(NFCCard(session: session, tag: tag)))
            return
        }
        // A bank card or a transit card without the OpenPGP application. Continue to search.
        session.restartPolling()
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: any Error) {
        let reason: HardwareKeyError =
            switch (error as? NFCReaderError)?.code {
            case .readerSessionInvalidationErrorUserCanceled: .cancelled
            case .readerSessionInvalidationErrorSessionTimeout: .timedOut
            // The app was signed without the NFC entitlement, or the iPhone cannot do this.
            case .readerErrorSecurityViolation, .readerErrorUnsupportedFeature: .nfcUnavailable
            default: .connectionLost
            }
        sender.yield(.ended(reason))
        sender.finish()
    }
}

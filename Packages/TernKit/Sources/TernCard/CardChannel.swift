import Foundation

/// The connection to a smart card. The app has one for USB and one for NFC.
public protocol CardTransport: Sendable {
    /// Sends one command (ISO 7816-4, short form) and returns the answer with the two status bytes at the end.
    func transmit(_ command: [UInt8]) async throws -> [UInt8]
}

public enum CardError: Error, Equatable, Sendable {
    /// The card has no OpenPGP application, or the application is not open.
    case noOpenPGP
    /// The place for the authentication key is empty.
    case noAuthenticationKey
    /// The associated value is a readable name, for example `RSA`.
    case unsupportedKey(String)
    /// The card is not the one that has the key.
    case differentKey
    /// The number of attempts before the card blocks the PIN. Nil if the card does not say it.
    case wrongPIN(attemptsLeft: Int?)
    case pinBlocked
    /// The card wants a derived value and not the PIN ("KDF"). Sending the PIN would use up an attempt.
    case derivedPIN
    /// The user did not touch the key in time, or refused on its screen.
    case notConfirmed
    /// The card refused a command. The value is its status.
    case refused(UInt16)
    /// The answer does not follow the standard.
    case damagedAnswer
}

/// Commands and answers that can be longer than one message.
struct CardChannel: Sendable {
    /// The largest answer that an OpenPGP card gives for the commands that Tern uses is much smaller.
    private static let maximumAnswer = 16 * 1024

    let transport: any CardTransport

    struct Answer {
        var data: [UInt8]
        var status: UInt16

        /// The data if the card accepted the command.
        func accepted() throws(CardError) -> [UInt8] {
            guard status == 0x9000 else { throw .refused(status) }
            return data
        }
    }

    /// - Parameter answers: Whether the card returns data.
    func send(
        class cla: UInt8 = 0, _ instruction: UInt8, _ p1: UInt8, _ p2: UInt8, _ data: [UInt8] = [], answers: Bool
    ) async throws -> Answer {
        // Long data goes in parts. All parts except the last one have the chaining bit.
        var rest = data[...]
        while rest.count > 255 {
            let part = rest.prefix(255)
            rest = rest.dropFirst(255)
            let answer = try await exchange([cla | 0x10, instruction, p1, p2, 255] + part)
            guard answer.status == 0x9000 else { return answer }
        }
        var command = [cla, instruction, p1, p2]
        if !rest.isEmpty { command += [UInt8(rest.count)] + rest }
        if answers { command.append(0) }

        var answer = try await exchange(command)
        // 61xx: there is more data.
        while answer.status >> 8 == 0x61 {
            let next = try await exchange([0, 0xC0, 0, 0, UInt8(answer.status & 0xFF)])
            // The size limit also stops a card that never ends its answer. An empty part would not get there.
            guard !next.data.isEmpty || next.status >> 8 != 0x61,
                answer.data.count + next.data.count <= Self.maximumAnswer
            else { throw CardError.damagedAnswer }
            answer = Answer(data: answer.data + next.data, status: next.status)
        }
        return answer
    }

    private func exchange(_ command: [UInt8]) async throws -> Answer {
        try Task.checkCancellation()
        let bytes = try await transport.transmit(command)
        guard bytes.count >= 2 else { throw CardError.damagedAnswer }
        return Answer(
            data: Array(bytes.dropLast(2)), status: UInt16(bytes[bytes.count - 2]) << 8 | UInt16(bytes[bytes.count - 1]))
    }
}

/// Finds a value in BER-TLV data (ISO 7816-4).
enum CardData {
    /// Looks at the top level and inside of the constructed values. Nil if there is no such tag or the data is damaged.
    static func value(of wanted: UInt32, in bytes: ArraySlice<UInt8>, depth: Int = 0) -> ArraySlice<UInt8>? {
        guard depth < 5 else { return nil }
        var rest = bytes
        while let first = rest.popFirst() {
            var tag = UInt32(first)
            if first & 0x1F == 0x1F {
                guard let second = rest.popFirst(), second < 0x80 else { return nil }
                tag = tag << 8 | UInt32(second)
            }
            guard let length = length(&rest), length <= rest.count else { return nil }
            let value = rest.prefix(length)
            rest = rest.dropFirst(length)
            if tag == wanted { return value }
            if first & 0x20 != 0, let found = Self.value(of: wanted, in: value, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func length(_ rest: inout ArraySlice<UInt8>) -> Int? {
        guard let first = rest.popFirst() else { return nil }
        if first < 0x80 { return Int(first) }
        let count = Int(first & 0x7F)
        guard (1...2).contains(count), rest.count >= count else { return nil }
        defer { rest = rest.dropFirst(count) }
        return rest.prefix(count).reduce(0) { $0 << 8 | Int($1) }
    }
}

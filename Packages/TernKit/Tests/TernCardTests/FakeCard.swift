import Crypto
import Foundation
import Synchronization
import TernCard
import TernCore

/// An OpenPGP card in memory. It follows the specification and not the code of Tern: short messages, chaining in both
/// directions, and a PIN that blocks.
final class FakeCard: CardTransport {
    enum Private: Sendable {
        case ed25519(Curve25519.Signing.PrivateKey)
        case p256(P256.Signing.PrivateKey)
        case p384(P384.Signing.PrivateKey)
        case p521(P521.Signing.PrivateKey)
    }

    struct State {
        var key: Private?
        var attributes: [UInt8]
        var manufacturer: [UInt8] = [0x00, 0x06]
        var pin = "123456"
        var attempts: UInt8 = 3
        var derivesPIN = false
        /// Answers a wrong PIN with 6982, as older cards do.
        var hidesAttempts = false
        /// The status of the signature command instead of a signature.
        var refusal: UInt16?
        /// The format of the Ledger app before version 3.1.
        var addsZeros = false
        /// The largest part of an answer.
        var partSize = 256
        /// The result of the PIN question on the device. Nil if the card has no screen.
        var screenAnswer: UInt16?
        var hasApplication = true
        var addsPointPrefix = false

        var isSelected = false
        var isVerified = false
        var chained: [UInt8] = []
        var pending: [UInt8] = []
        var commands: [[UInt8]] = []
    }

    private let state: Mutex<State>

    init(_ key: Private?, _ change: (inout State) -> Void = { _ in }) {
        var state = State(key: key, attributes: Self.attributes(of: key))
        change(&state)
        self.state = Mutex(state)
    }

    var commands: [[UInt8]] { state.withLock { $0.commands } }
    var attempts: UInt8 { state.withLock { $0.attempts } }
    var pinWasSent: Bool { commands.contains { $0[1] == 0x20 } }

    func transmit(_ command: [UInt8]) async throws -> [UInt8] { state.withLock { Self.answer(command, &$0) } }

    private static func attributes(of key: Private?) -> [UInt8] {
        switch key {
        case .ed25519, nil: [0x16, 0x2B, 0x06, 0x01, 0x04, 0x01, 0xDA, 0x47, 0x0F, 0x01]
        case .p256: [0x13, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]
        case .p384: [0x13, 0x2B, 0x81, 0x04, 0x00, 0x22]
        case .p521: [0x13, 0x2B, 0x81, 0x04, 0x00, 0x23, 0xFF]
        }
    }

    private static func answer(_ command: [UInt8], _ state: inout State) -> [UInt8] {
        state.commands.append(command)
        func status(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }
        // The four forms of a short command.
        guard command.count >= 4 else { return status(0x6700) }
        var data: [UInt8] = []
        if command.count > 5 {
            let length = Int(command[4])
            guard length > 0, command.count == 5 + length || command.count == 6 + length else { return status(0x6700) }
            data = Array(command[5..<5 + length])
        }
        if command[0] & 0x10 != 0, command[0] != 0xEF {
            state.chained += data
            return status(0x9000)
        }
        data = state.chained + data
        state.chained = []

        func send(_ bytes: [UInt8]) -> [UInt8] {
            let part = bytes.prefix(state.partSize)
            state.pending = Array(bytes.dropFirst(state.partSize))
            let rest = state.pending.count
            return part + status(rest == 0 ? 0x9000 : 0x6100 | UInt16(rest > 255 ? 0 : rest))
        }

        if command[1] == 0xC0 { return send(state.pending) }
        if command[1] == 0xA4 {
            state.isSelected = state.hasApplication && data == [0xD2, 0x76, 0x00, 0x01, 0x24, 0x01]
            return status(state.isSelected ? 0x9000 : 0x6A82)
        }
        guard state.isSelected else { return status(0x6D00) }
        switch (command[0], command[1], command[2], command[3]) {
        case (0, 0xCA, 0x00, 0x6E): return send(properties(state))
        case (0, 0xCA, 0x00, 0xF9):
            return state.derivesPIN ? send([0x81, 0x01, 0x03, 0x82, 0x01, 0x08]) : status(0x6A88)
        case (0, 0x47, 0x81, 0x00):
            guard data == [0xA4, 0x00] else { return status(0x6A80) }
            guard var point = point(of: state.key) else { return status(0x6A88) }
            if state.addsPointPrefix { point = [0x40] + point }
            return send(tlv([0x7F, 0x49], tlv([0x86], point)))
        case (0xEF, 0x20, 0x00, 0x82):
            guard let answer = state.screenAnswer else { return status(0x6E00) }
            state.isVerified = answer == 0x9000
            return status(answer)
        case (0, 0x20, 0x00, 0x82):
            guard state.attempts > 0 else { return status(0x6983) }
            if data == Array(state.pin.utf8) {
                (state.attempts, state.isVerified) = (3, true)
                return status(0x9000)
            }
            state.attempts -= 1
            return status(state.hidesAttempts ? 0x6982 : 0x63C0 | UInt16(state.attempts))
        case (0, 0x88, 0x00, 0x00):
            guard state.isVerified else { return status(0x6982) }
            if let refusal = state.refusal { return status(refusal) }
            guard var signature = signature(of: data, with: state.key) else { return status(0x6A80) }
            if state.addsZeros {
                let half = signature.count / 2
                signature = [0] + signature[..<half] + [0] + signature[half...]
            }
            return send(signature)
        default: return status(0x6D00)
        }
    }

    private static func tlv(_ tag: [UInt8], _ value: [UInt8]) -> [UInt8] {
        switch value.count {
        case ..<128: tag + [UInt8(value.count)] + value
        case ..<256: tag + [0x81, UInt8(value.count)] + value
        default: tag + [0x82, UInt8(value.count >> 8), UInt8(value.count & 0xFF)] + value
        }
    }

    private static func properties(_ state: State) -> [UInt8] {
        let id: [UInt8] =
            [0xD2, 0x76, 0x00, 0x01, 0x24, 0x01, 0x03, 0x04] + state.manufacturer + [0x12, 0x34, 0xAB, 0xCD, 0, 0]
        let attributes =
            tlv([0xC0], Array(repeating: 0, count: 10)) + tlv([0xC1], [0x01, 0x08, 0x00, 0x00, 0x11, 0x00])
            + tlv([0xC2], [0x01, 0x08, 0x00, 0x00, 0x11, 0x00]) + tlv([0xC3], state.attributes)
            + tlv([0xC4], [0x01, 0x7F, 0x7F, 0x7F, state.attempts, 0, 3])
            + tlv([0xC5], Array(repeating: 0xC3, count: 80)) + tlv([0xC6], Array(repeating: 0, count: 80))
        return tlv([0x6E], tlv([0x4F], id) + tlv([0x5F, 0x52], Array(repeating: 0, count: 10)) + tlv([0x73], attributes))
    }

    private static func point(of key: Private?) -> [UInt8]? {
        switch key {
        case nil: nil
        case .ed25519(let key): Array(key.publicKey.rawRepresentation)
        case .p256(let key): Array(key.publicKey.x963Representation)
        case .p384(let key): Array(key.publicKey.x963Representation)
        case .p521(let key): Array(key.publicKey.x963Representation)
        }
    }

    /// The card gets a finished hash for ECDSA.
    private struct GivenDigest<Kind: HashFunction>: Digest {
        static var byteCount: Int { Kind.Digest.byteCount }
        let bytes: [UInt8]
        func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
            try bytes.withUnsafeBytes(body)
        }
        func makeIterator() -> Array<UInt8>.Iterator { bytes.makeIterator() }
        var description: String { "digest" }
        static func == (one: Self, two: Self) -> Bool { one.bytes == two.bytes }
        func hash(into hasher: inout Hasher) { hasher.combine(bytes) }
    }

    private static func signature(of input: [UInt8], with key: Private?) -> [UInt8]? {
        switch key {
        case nil: nil
        case .ed25519(let key): (try? key.signature(for: input)).map(Array.init)
        case .p256(let key):
            input.count == 32
                ? (try? key.signature(for: GivenDigest<SHA256>(bytes: input))).map { Array($0.rawRepresentation) } : nil
        case .p384(let key):
            input.count == 48
                ? (try? key.signature(for: GivenDigest<SHA384>(bytes: input))).map { Array($0.rawRepresentation) } : nil
        case .p521(let key):
            input.count == 64
                ? (try? key.signature(for: GivenDigest<SHA512>(bytes: input))).map { Array($0.rawRepresentation) } : nil
        }
    }
}

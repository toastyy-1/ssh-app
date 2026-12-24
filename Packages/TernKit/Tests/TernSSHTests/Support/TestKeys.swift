import Crypto
import NIOSSH
import Testing

@testable import TernKeys

/// The keys of the tests. This is the only place that depends on how `SigningKey` values are made.
struct TestKey: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let key: SigningKey
    private let sign: @Sendable ([UInt8]) throws -> [UInt8]
    var line: String { key.publicKeyLine }

    init(_ name: String, _ key: NIOSSHPrivateKey, sign: @escaping @Sendable ([UInt8]) throws -> [UInt8]) {
        testDescription = name
        self.key = SigningKey(nioKey: key)
        self.sign = sign
    }

    /// The signature as a smart card gives it.
    func rawSignature(of message: [UInt8]) throws -> [UInt8] { try sign(message) }
}

enum TestKeys {
    static let ed25519 = {
        let key = Curve25519.Signing.PrivateKey()
        return TestKey("Ed25519", .init(ed25519Key: key)) { Array(try key.signature(for: $0)) }
    }()
    static let all = {
        let p256 = P256.Signing.PrivateKey()
        let p384 = P384.Signing.PrivateKey()
        let p521 = P521.Signing.PrivateKey()
        return [
            ed25519,
            TestKey("ECDSA P-256", .init(p256Key: p256)) { Array(try p256.signature(for: $0).rawRepresentation) },
            TestKey("ECDSA P-384", .init(p384Key: p384)) { Array(try p384.signature(for: $0).rawRepresentation) },
            TestKey("ECDSA P-521", .init(p521Key: p521)) { Array(try p521.signature(for: $0).rawRepresentation) },
        ]
    }()
}

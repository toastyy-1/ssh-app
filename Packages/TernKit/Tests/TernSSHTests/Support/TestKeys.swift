import Crypto
import NIOSSH
import Testing

@testable import TernKeys

/// The keys of the tests. This is the only place that depends on how `SigningKey` values are made.
struct TestKey: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let key: SigningKey
    var line: String { key.publicKeyLine }
}

enum TestKeys {
    static let ed25519 = TestKey(testDescription: "Ed25519", key: SigningKey(nioKey: .init(ed25519Key: .init())))
    static let all = [
        ed25519,
        TestKey(testDescription: "ECDSA P-256", key: SigningKey(nioKey: .init(p256Key: .init()))),
        TestKey(testDescription: "ECDSA P-384", key: SigningKey(nioKey: .init(p384Key: .init()))),
        TestKey(testDescription: "ECDSA P-521", key: SigningKey(nioKey: .init(p521Key: .init()))),
    ]
}

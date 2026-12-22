import Crypto
import NIOSSH

/// A key that can sign for SSH. It hides where the private key is.
public struct SigningKey: Sendable {
    public let nioKey: NIOSSHPrivateKey

    /// `algorithm base64`, without a comment.
    public var publicKeyLine: String { String(openSSHPublicKey: nioKey.publicKey) }

    init(nioKey: NIOSSHPrivateKey) {
        self.nioKey = nioKey
    }

    public init(_ key: SoftwareKey) {
        switch key.material {
        case .ed25519(let key): self.init(nioKey: NIOSSHPrivateKey(ed25519Key: key))
        case .p256(let key): self.init(nioKey: NIOSSHPrivateKey(p256Key: key))
        case .p384(let key): self.init(nioKey: NIOSSHPrivateKey(p384Key: key))
        case .p521(let key): self.init(nioKey: NIOSSHPrivateKey(p521Key: key))
        }
    }

    public init(ed25519 key: Curve25519.Signing.PrivateKey) {
        self.init(nioKey: NIOSSHPrivateKey(ed25519Key: key))
    }

    #if canImport(Darwin)
    /// Authenticate the key's `LAContext` first. NIOSSH signs on the network thread, and a Face ID dialog must not
    /// block that thread.
    public init(_ key: SecureEnclave.P256.Signing.PrivateKey) {
        self.init(nioKey: NIOSSHPrivateKey(secureEnclaveP256Key: key))
    }
    #endif
}

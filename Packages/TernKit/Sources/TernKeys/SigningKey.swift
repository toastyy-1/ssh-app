import Crypto
import NIOSSH

/// A key that can sign for SSH. It hides where the private key is.
public struct SigningKey: Sendable {
    public enum Storage: Sendable {
        /// NIOSSH can sign with this key immediately.
        case local(NIOSSHPrivateKey)
        /// Something else signs, and this can take as long as the user needs.
        case external(NIOSSHPublicKey, sign: @Sendable (_ message: [UInt8]) async throws -> [UInt8])
    }

    public let storage: Storage

    /// `algorithm base64`, without a comment.
    public var publicKeyLine: String {
        switch storage {
        case .local(let key): String(openSSHPublicKey: key.publicKey)
        case .external(let key, _): String(openSSHPublicKey: key)
        }
    }

    init(nioKey: NIOSSHPrivateKey) {
        storage = .local(nioKey)
    }

    /// A key on another device. Nil if the public key is damaged or of a type that Tern does not support.
    ///
    /// - Parameter sign: Returns 64 bytes for Ed25519, and `r || s` for ECDSA. The engine checks the result and cancels
    ///   the task if the connection ends. If this throws an `SSHError`, the connection ends with that error.
    public init?(publicKeyLine: String, sign: @escaping @Sendable (_ message: [UInt8]) async throws -> [UInt8]) {
        guard let key = try? NIOSSHPublicKey(openSSHPublicKey: publicKeyLine) else { return nil }
        storage = .external(key, sign: sign)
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

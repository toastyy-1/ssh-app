//===----------------------------------------------------------------------===//
//
// TERN PATCH: this file is not part of upstream swift-nio-ssh.
// See Vendor/swift-nio-ssh/TERN-PATCHES.md.
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import Crypto
import NIOCore
import NIOFoundationCompat

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Hybrid post-quantum key exchange `mlkem768x25519-sha256`, as specified by RFC 10042.
///
/// The client sends `C_INIT = ML-KEM-768 encapsulation key || X25519 public key`.
/// The server replies with `S_REPLY = ML-KEM-768 ciphertext || X25519 public key`.
/// The shared secret is `K = SHA256(K_PQ || K_CL)`.
///
/// Unlike the classical exchanges, `K` is encoded as an SSH `string`, not as an `mpint`, both in the exchange hash
/// and in key derivation.
///
/// This file only composes primitives from CryptoKit / swift-crypto. It implements no cryptographic primitive.
struct MLKEM768X25519KeyExchange: EllipticCurveKeyExchangeProtocol {
    static let keyExchangeAlgorithmNames: [Substring] = ["mlkem768x25519-sha256"]

    static let encapsulationKeyByteCount = 1184
    static let ciphertextByteCount = 1088
    static let x25519KeyByteCount = 32

    private let role: SSHConnectionRole
    private let previousSessionIdentifier: ByteBuffer?
    private let classicalKey: Curve25519.KeyAgreement.PrivateKey
    /// Only the client generates an ML-KEM key pair. The server encapsulates to it.
    private let decapsulationKey: MLKEM768.PrivateKey?

    init(ourRole: SSHConnectionRole, previousSessionIdentifier: ByteBuffer?) {
        self.role = ourRole
        self.previousSessionIdentifier = previousSessionIdentifier
        self.classicalKey = Curve25519.KeyAgreement.PrivateKey()
        if ourRole.isClient {
            // The protocol does not let initialisers throw. Generation only fails if the platform cannot provide
            // randomness, and then there is no safe way to continue.
            do {
                self.decapsulationKey = try MLKEM768.PrivateKey()
            } catch {
                preconditionFailure("ML-KEM-768 key generation failed: \(error)")
            }
        } else {
            self.decapsulationKey = nil
        }
    }

    func initiateKeyExchangeClientSide(allocator: ByteBufferAllocator) -> SSHMessage.KeyExchangeECDHInitMessage {
        precondition(self.role.isClient, "Only clients may initiate the client side key exchange!")
        return .init(publicKey: self.clientInit(allocator: allocator))
    }

    mutating func completeKeyExchangeServerSide(
        clientKeyExchangeMessage message: SSHMessage.KeyExchangeECDHInitMessage,
        serverHostKey: NIOSSHPrivateKey,
        initialExchangeBytes: inout ByteBuffer,
        allocator: ByteBufferAllocator,
        expectedKeySizes: ExpectedKeySizes
    ) throws -> (KeyExchangeResult, SSHMessage.KeyExchangeECDHReplyMessage) {
        precondition(self.role.isServer, "Only servers may receive a client key exchange packet!")

        var clientInit = message.publicKey
        guard clientInit.readableBytes == Self.encapsulationKeyByteCount + Self.x25519KeyByteCount,
            let encapsulationKeyBytes = clientInit.readSlice(length: Self.encapsulationKeyByteCount)
        else {
            throw Self.malformed("client init has the wrong length")
        }

        let encapsulationKey = try MLKEM768.PublicKey(rawRepresentation: encapsulationKeyBytes.readableBytesView)
        let clientClassicalKey = try Curve25519.KeyAgreement.PublicKey(
            rawRepresentation: clientInit.readableBytesView
        )
        let encapsulation = try encapsulationKey.encapsulate()
        let classicalSecret = try self.classicalKey.generatedSharedSecret(with: clientClassicalKey)

        var serverReply = allocator.buffer(capacity: Self.ciphertextByteCount + Self.x25519KeyByteCount)
        serverReply.writeContiguousBytes(encapsulation.encapsulated)
        serverReply.writeContiguousBytes(self.classicalKey.publicKey.rawRepresentation)

        let (exchangeHash, result) = self.finalize(
            postQuantumSecret: encapsulation.sharedSecret,
            classicalSecret: classicalSecret,
            hostKey: serverHostKey.publicKey,
            clientInit: message.publicKey,
            serverReply: serverReply,
            initialExchangeBytes: &initialExchangeBytes,
            allocator: allocator,
            expectedKeySizes: expectedKeySizes
        )

        let reply = SSHMessage.KeyExchangeECDHReplyMessage(
            hostKey: serverHostKey.publicKey,
            publicKey: serverReply,
            signature: try serverHostKey.sign(digest: exchangeHash)
        )
        return (result, reply)
    }

    mutating func receiveServerKeyExchangePayload(
        serverKeyExchangeMessage message: SSHMessage.KeyExchangeECDHReplyMessage,
        initialExchangeBytes: inout ByteBuffer,
        allocator: ByteBufferAllocator,
        expectedKeySizes: ExpectedKeySizes
    ) throws -> KeyExchangeResult {
        guard self.role.isClient, let decapsulationKey = self.decapsulationKey else {
            preconditionFailure("Only clients may receive a server key exchange packet!")
        }

        var serverReply = message.publicKey
        guard serverReply.readableBytes == Self.ciphertextByteCount + Self.x25519KeyByteCount,
            let ciphertext = serverReply.readSlice(length: Self.ciphertextByteCount)
        else {
            throw Self.malformed("server reply has the wrong length")
        }

        let serverClassicalKey = try Curve25519.KeyAgreement.PublicKey(
            rawRepresentation: serverReply.readableBytesView
        )
        let postQuantumSecret = try decapsulationKey.decapsulate(Data(ciphertext.readableBytesView))
        // `generatedSharedSecret` also rejects low-order points, which give an all-zero secret.
        let classicalSecret = try self.classicalKey.generatedSharedSecret(with: serverClassicalKey)

        let (exchangeHash, result) = self.finalize(
            postQuantumSecret: postQuantumSecret,
            classicalSecret: classicalSecret,
            hostKey: message.hostKey,
            clientInit: self.clientInit(allocator: allocator),
            serverReply: message.publicKey,
            initialExchangeBytes: &initialExchangeBytes,
            allocator: allocator,
            expectedKeySizes: expectedKeySizes
        )

        guard message.hostKey.isValidSignature(message.signature, for: exchangeHash) else {
            throw NIOSSHError.invalidExchangeHashSignature
        }
        return result
    }
}

extension MLKEM768X25519KeyExchange {
    private static func malformed(_ violation: String) -> NIOSSHError {
        NIOSSHError.protocolViolation(protocolName: "mlkem768x25519-sha256", violation: violation)
    }

    private func clientInit(allocator: ByteBufferAllocator) -> ByteBuffer {
        guard let decapsulationKey = self.decapsulationKey else {
            preconditionFailure("Only clients have a decapsulation key")
        }
        var buffer = allocator.buffer(capacity: Self.encapsulationKeyByteCount + Self.x25519KeyByteCount)
        buffer.writeContiguousBytes(decapsulationKey.publicKey.rawRepresentation)
        buffer.writeContiguousBytes(self.classicalKey.publicKey.rawRepresentation)
        return buffer
    }

    private func finalize(
        postQuantumSecret: SymmetricKey,
        classicalSecret: SharedSecret,
        hostKey: NIOSSHPublicKey,
        clientInit: ByteBuffer,
        serverReply: ByteBuffer,
        initialExchangeBytes: inout ByteBuffer,
        allocator: ByteBufferAllocator,
        expectedKeySizes: ExpectedKeySizes
    ) -> (exchangeHash: SHA256.Digest, result: KeyExchangeResult) {
        // K = SHA256(K_PQ || K_CL)
        var secretHasher = SHA256()
        postQuantumSecret.withUnsafeBytes { secretHasher.update(bufferPointer: $0) }
        classicalSecret.withUnsafeBytes { secretHasher.update(bufferPointer: $0) }
        let sharedSecret = secretHasher.finalize()

        // H = SHA256(V_C || V_S || I_C || I_S || K_S || C_INIT || S_REPLY || K)
        initialExchangeBytes.writeCompositeSSHString { $0.writeSSHHostKey(hostKey) }
        initialExchangeBytes.writeSSHString(clientInit.readableBytesView)
        initialExchangeBytes.writeSSHString(serverReply.readableBytesView)

        var exchangeHasher = SHA256()
        exchangeHasher.update(data: initialExchangeBytes.readableBytesView)
        exchangeHasher.updateAsSSHString(sharedSecret)
        let exchangeHash = exchangeHasher.finalize()

        let sessionID: ByteBuffer
        if let previous = self.previousSessionIdentifier {
            sessionID = previous
        } else {
            var bytes = allocator.buffer(capacity: SHA256.Digest.byteCount)
            bytes.writeContiguousBytes(exchangeHash)
            sessionID = bytes
        }

        // HASH(K || H || letter || session_id), see RFC 4253 section 7.2.
        var baseHasher = SHA256()
        baseHasher.updateAsSSHString(sharedSecret)
        exchangeHash.withUnsafeBytes { baseHasher.update(bufferPointer: $0) }

        func derive(_ letter: Character, _ size: Int) -> SHA256.Digest {
            // Each negotiable protection scheme needs at most one hash output of key material.
            precondition(size <= SHA256.Digest.byteCount, "key expansion is not implemented")
            var hasher = baseHasher
            hasher.update(data: [letter.asciiValue!])
            hasher.update(data: sessionID.readableBytesView)
            return hasher.finalize()
        }
        func iv(_ letter: Character) -> [UInt8] {
            Array(derive(letter, expectedKeySizes.ivSize).prefix(expectedKeySizes.ivSize))
        }
        func key(_ letter: Character, _ size: Int) -> SymmetricKey {
            derive(letter, size).withUnsafeBytes { SymmetricKey(data: UnsafeRawBufferPointer(rebasing: $0.prefix(size))) }
        }

        // A, C, E are client to server. B, D, F are server to client.
        let isClient = self.role.isClient
        let keys = NIOSSHSessionKeys(
            initialInboundIV: iv(isClient ? "B" : "A"),
            initialOutboundIV: iv(isClient ? "A" : "B"),
            inboundEncryptionKey: key(isClient ? "D" : "C", expectedKeySizes.encryptionKeySize),
            outboundEncryptionKey: key(isClient ? "C" : "D", expectedKeySizes.encryptionKeySize),
            inboundMACKey: key(isClient ? "F" : "E", expectedKeySizes.macKeySize),
            outboundMACKey: key(isClient ? "E" : "F", expectedKeySizes.macKeySize)
        )
        return (exchangeHash, KeyExchangeResult(sessionID: sessionID, keys: keys))
    }
}

extension SHA256 {
    /// Hashes `digest` as an SSH `string`: a 4-byte big-endian length, then the bytes.
    fileprivate mutating func updateAsSSHString(_ digest: SHA256.Digest) {
        withUnsafeBytes(of: UInt32(SHA256.Digest.byteCount).bigEndian) { self.update(bufferPointer: $0) }
        digest.withUnsafeBytes { self.update(bufferPointer: $0) }
    }
}

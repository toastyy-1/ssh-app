# Changes to swift-nio-ssh

Upstream: https://github.com/apple/swift-nio-ssh, release 0.15.5, commit `e5c5ca7f3a57d8a5361e8c773c9ef98d8db3ca7e`.
Only `Sources/NIOSSH`, `Tests/NIOSSHTests`, `Package.swift` and `LICENSE.txt` are copied. Each change has a `TERN PATCH` comment.

1. **Hybrid post-quantum key exchange** `mlkem768x25519-sha256` (RFC 10042). New file `Key Exchange/MLKEM768X25519KeyExchange.swift`. It composes CryptoKit / swift-crypto primitives and implements none.
2. **Key exchange order:** hybrid, X25519, P-384, P-256, P-521.
3. **Keyboard-interactive authentication** (RFC 4256), client side only. Message 60 means `INFO_REQUEST` for a client and `PK_OK` for a server.
4. **Encrypted keepalive:** `NIOSSHHandler.sendKeepAlive(promise:)`.
5. **Negotiated algorithms:** `SSHClientConfiguration.negotiatedAlgorithmsHandler`.
6. **Package manifest:** examples removed; minimum systems raised to iOS 26 and macOS 26 for ML-KEM.

## How to update

1. Copy the new release over this folder.
2. Apply the changes again. `git log -p Vendor/swift-nio-ssh` shows them.
3. Run `swift test` here and `swift test` in `Packages/TernKit`.

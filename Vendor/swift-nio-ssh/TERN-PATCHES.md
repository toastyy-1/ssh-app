# Changes to swift-nio-ssh

Upstream: https://github.com/apple/swift-nio-ssh, release 0.15.5, commit `e5c5ca7f3a57d8a5361e8c773c9ef98d8db3ca7e`.
Only `Sources/NIOSSH`, `Tests/NIOSSHTests`, `Package.swift` and `LICENSE.txt` are copied. Each change has a `TERN PATCH` comment.

1. **Hybrid post-quantum key exchange** `mlkem768x25519-sha256` (RFC 10042). New file `Key Exchange/MLKEM768X25519KeyExchange.swift`. It composes CryptoKit / swift-crypto primitives and implements none.
2. **Key exchange order:** hybrid, X25519, P-384, P-256, P-521.
3. **Keyboard-interactive authentication** (RFC 4256), client side only. Message 60 means `INFO_REQUEST` for a client and `PK_OK` for a server.
4. **Encrypted keepalive:** `NIOSSHHandler.sendKeepAlive(promise:)`.
5. **Negotiated algorithms:** `SSHClientConfiguration.negotiatedAlgorithmsHandler`.
6. **Package manifest:** examples removed; minimum systems raised to iOS 26 and macOS 26 for ML-KEM.
7. **Channel messages during a new key exchange:** the handler holds them and sends them after NEWKEYS. Upstream refused them, and data or window updates were lost without an error.
8. **Maximum packet size 0:** a channel whose peer announces this is refused. Upstream went into an endless loop.
9. **Empty channel data:** dropped. It costs no window, so a server could fill the memory with it.
10. **`NIOSSHDisconnectEvent`:** tells the client that the server sent `SSH_MSG_DISCONNECT`, and that the network did not just fail.
11. **EOF after the EOF of the peer:** permitted. Upstream has two states exchanged in `sendChannelEOF`, so the channel closed with an error and the exit status was lost.
12. **External keys:** `NIOSSHUserAuthenticationOffer.Offer.externalKey`. Something outside the library makes the signature, for example a smart card, and can take a long time for it. The library checks the signature before it sends it.

`Tests/NIOSSHTests/TernPatchTests.swift` tests these changes.

Notes for users of the library, not changed here:

- The description of a `NIOSSHError` can hold a complete message, also one with a password. Never show or log it.
- Without an `inboundChildChannelInitializer`, a client accepts channels that the server opens. Pass one that fails.
- The library never starts a new key exchange itself. It relies on the server for that.

## How to update

1. Copy the new release over this folder.
2. Apply the changes again. `git log -p Vendor/swift-nio-ssh` shows them.
3. Run `swift test` here and `swift test` in `Packages/TernKit`.

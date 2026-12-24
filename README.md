<p align="center"><img src="App/Tern/Assets.xcassets/AppIcon.appiconset/icon.png" width="128" alt=""></p>

# Tern

A private, secure SSH terminal for iPhone. It has no account and no cloud, and all data stays on the device.

**[Install on an iPhone](https://toastyy-1.github.io/ssh-app/)** · [Set up a release](docs/RELEASE.md) · [Design](docs/PLAN.md) · [Security model](docs/SECURITY.md)

> Tern is in development. The lists below describe version 1 as planned in [docs/PLAN.md](docs/PLAN.md). The install page works only for iPhones that are registered for the build.

## Features

- **Terminal:** one row of extra keys, an arrow pad, pinch to change the text size, hardware keyboards, themes
- **Many sessions:** a session switcher with live previews, and a second terminal over the same connection
- **Continue where you stopped:** automatic reconnect, with `tmux` if the server has it
- **Files:** an SFTP browser to upload, download, rename, preview and edit
- **Snippets:** saved commands with values that you enter when you run them
- **Updates:** a button in the app that opens the install dialog of iOS

## Privacy and security

- **On this iPhone only.** No iCloud, no analytics, no crash reports. Files are excluded from the device backup. If you lose the iPhone, the data is lost, so keep a second way to enter your servers.
- **Keys in hardware.** New keys are made in the Secure Enclave and cannot leave it. Imported keys and passwords are in the Keychain behind Face ID or the passcode.
- **Security keys.** Sign in with the OpenPGP authentication key (Ed25519 or ECDSA) of a YubiKey over USB-C or NFC, or of a Ledger over USB-C. Ledger's OpenPGP app has no Bluetooth.
- **Encrypted server list.** App lock drops the key of the encrypted file. It is not only a cover.
- **Modern algorithms only,** with post-quantum key exchange (ML-KEM-768 with X25519) if the server supports it. A changed host key blocks the connection.
- **Two kinds of network connection:** to your servers, and to the update page if you permit it.

The [security model](docs/SECURITY.md) also says what Tern does not protect against. To report a problem, use a private security advisory on GitHub and not a public issue.

## Build

You need a Mac with Xcode 26.6 or 27. The minimum system is iOS 26.1.

```sh
git clone https://github.com/toastyy-1/ssh-app.git
open ssh-app/App/Tern.xcodeproj
```

Select your team under *Signing & Capabilities* and run the scheme **Tern**. The logic also builds and tests on Linux:

```sh
swift test --package-path Packages/TernKit
python3 scripts/ci/test_release.py
```

## Structure

| Folder | Content |
|---|---|
| `App/` | The iPhone app (SwiftUI) and its tests |
| `Packages/TernKit/` | SSH, SFTP, keys and models, without UI |
| `Vendor/swift-nio-ssh/` | Apple's SSH library with a small, [documented patch](Vendor/swift-nio-ssh/TERN-PATCHES.md) |
| `scripts/ci/`, `site/` | Release scripts and the install page |
| `docs/` | Plan, security model, contracts between modules, release guide |

## Licences

Tern uses [swift-nio-ssh](https://github.com/apple/swift-nio-ssh), [swift-nio](https://github.com/apple/swift-nio) and [swift-crypto](https://github.com/apple/swift-crypto) (Apache 2.0), [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT), and `bcrypt_pbkdf` from OpenBSD (ISC and BSD). The licence for the code of Tern itself is not chosen yet.

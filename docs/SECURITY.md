# Tern security model

## What we protect

1. Private keys and passwords.
2. The list of servers, users and commands. For many people this list is sensitive too.
3. The content of terminal sessions and files.
4. The integrity of commands that the user sends.

## Attackers and answers

| Attacker | Answer |
|---|---|
| Network attacker who reads or changes traffic | SSH with authenticated modern algorithms. Host key check on each connection and on each re-key. |
| Attacker who records traffic now and has a quantum computer later | Hybrid ML-KEM-768 + X25519 key exchange if the server supports it. The session details show which exchange is in use. |
| Attacker who imitates a server | First connection shows the fingerprint. A changed key blocks the connection. |
| Hostile or compromised server | Memory-safe parsers with size limits, also for one character in the terminal. No agent forwarding. No clipboard read. Clipboard write is off by default. Server text is cleaned before it appears outside the terminal. File names from the server cannot escape the download folder. |
| Person who takes a locked phone | iOS Data Protection (`complete`), Keychain items that need a passcode, vault key behind user presence. |
| Person who holds an unlocked phone | App lock needs Face ID or the passcode. The vault key is not in memory while the app is locked. Downloads are behind the lock too. Open sessions stay alive but are covered. |
| Another app on the phone | iOS sandbox. Keyboards from other apps are refused, because they can read passwords and commands. Keychain without shared access groups. Copied text is local and expires after 10 minutes. |
| Cloud or backup leak | Nothing is in a cloud. Files are excluded from backup. Keychain items do not move to another device. |
| Supply-chain attacker | Exact versions, committed lock file, vendored SSH core and terminal, Actions and the test container pinned by hash, signing secrets only on `main`. |

## What we do not claim

- A phone with a compromised operating system is not safe. Tern has no jailbreak detection, because that gives false confidence.
- Swift cannot guarantee that it erases a `String` or `Data` from memory. We keep secrets for a short time and in few places, and Secure Enclave keys never enter memory.
- If you choose a lock delay, iOS can suspend the app before the delay is over. The vault key then stays in the suspended app until the app runs again. With "immediately", the default, this does not happen.
- The privacy cover does not appear while a Face ID dialog of the app is open.
- The same is true while the NFC sheet for a security key is open.
- A PIN that you type in Tern for a security key is in memory until the sheet closes. Tern never stores it. A device with its own screen, such as a Ledger, asks for the PIN itself, and Tern never sees it.
- If you lose a security key, you lose its private key. Install a second key on your servers.
- Metadata such as the server address and the traffic volume is visible to the network.
- If you lose the phone, the data is lost. This is the price of "no cloud". Keep a second way to enter your servers.

## Storage

| Data | Location | Protection |
|---|---|---|
| Secure Enclave key handle | Keychain | Useless without this device's Secure Enclave. Access control: `privateKeyUsage` + `userPresence` |
| Imported private keys, passwords | Keychain | `WhenPasscodeSetThisDeviceOnly` + `userPresence` |
| Vault key (256 bit) | Keychain | `WhenPasscodeSetThisDeviceOnly` + `userPresence` |
| Keys on a security key (YubiKey, Ledger, OpenPGP card) | On that device | The device needs its PIN, and possibly a touch. Tern stores only the public key, the manufacturer and the serial number, in the vault. |
| Hosts, snippets, known hosts, key names | `Application Support/vault.tern` | AES-256-GCM with the format version as authenticated data, Data Protection `complete`, excluded from backup |
| Theme, text size, lock time, time of the last update check | `Application Support/settings.plist` | Not sensitive, excluded from backup. This is not `UserDefaults`, because iOS puts that into the iCloud backup. |
| Downloaded files | `Application Support/Downloads` | Behind the app lock, Data Protection `complete`, excluded from backup. Not visible in the Files app. The share sheet copies a file to another app if the user wants that. |

If the user turns off the device passcode, iOS deletes the `WhenPasscodeSet` items. The vault then cannot open. This is the intended result.

## Update channel

The app reads one JSON file from a constant HTTPS address, takes only an integer build number and a version text from it, and builds the install link itself. iOS accepts an update only if the bundle identifier and Apple team match and the signature is valid. A person who controls the web page can thus not replace the app with another team's app.

Such a person has two weaker possibilities. They can offer an *older* build that we signed. And, because the public file contains the device identifiers, they can offer a second app with the name Tern from another team. That app cannot read the data of Tern, but it could ask for passwords. Install Tern only from the address in the README, and never accept a second Tern next to the first one.

The installed file is public. An ad hoc build contains the identifiers of the devices that may run it and the name of the signing team. See `docs/RELEASE.md`.

## Report a problem

Use a private security advisory on the GitHub repository. Do not open a public issue.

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
| Hostile or compromised server | Memory-safe parsers with size limits. No agent forwarding. No clipboard read. Clipboard write is off by default. Server text is cleaned before it appears outside the terminal. File names from the server cannot escape the download folder. |
| Person who takes a locked phone | iOS Data Protection (`complete`), Keychain items that need a passcode, vault key behind user presence. |
| Person who holds an unlocked phone | App lock needs Face ID or the passcode. The vault key is not in memory while the app is locked. Open sessions stay alive but are covered. |
| Another app on the phone | iOS sandbox. Keyboards from other apps are refused, because they can read passwords and commands. Keychain without shared access groups. Clipboard items are local and expire. |
| Cloud or backup leak | Nothing is in a cloud. Files are excluded from backup. Keychain items do not move to another device. |
| Supply-chain attacker | Exact versions, committed lock file, vendored SSH core, Actions pinned by commit, signing secrets only on `main`. |

## What we do not claim

- A phone with a compromised operating system is not safe. Tern has no jailbreak detection, because that gives false confidence.
- Swift cannot guarantee that it erases a `String` or `Data` from memory. We keep secrets for a short time and in few places, and Secure Enclave keys never enter memory.
- Metadata such as the server address and the traffic volume is visible to the network.
- If you lose the phone, the data is lost. This is the price of "no cloud". Keep a second way to enter your servers.

## Storage

| Data | Location | Protection |
|---|---|---|
| Secure Enclave key handle | Keychain | Useless without this device's Secure Enclave. Access control: `privateKeyUsage` + `userPresence` |
| Imported private keys, passwords | Keychain | `WhenPasscodeSetThisDeviceOnly` + `userPresence` |
| Vault key (256 bit) | Keychain | `WhenPasscodeSetThisDeviceOnly` + `userPresence` |
| Hosts, snippets, known hosts, key names | `Application Support/vault.tern` | AES-256-GCM with the format version as authenticated data, Data Protection `complete`, excluded from backup |
| Theme, text size, lock time | `UserDefaults` | Not sensitive |
| Downloaded files | App container, `Documents` | Data Protection `complete`, excluded from backup. The user decides if a file goes to another app. |

If the user turns off the device passcode, iOS deletes the `WhenPasscodeSet` items. The vault then cannot open. This is the intended result.

## Update channel

The app reads one JSON file from a constant HTTPS address, takes only an integer build number and a version text from it, and builds the install link itself. iOS accepts an update only if the bundle identifier and Apple team match and the signature is valid. A person who controls the web page can thus not replace the app with another team's app.

The installed file is public. An ad hoc build contains the identifiers of the devices that may run it and the name of the signing team. See `docs/RELEASE.md`.

## Report a problem

Use a private security advisory on the GitHub repository. Do not open a public issue.

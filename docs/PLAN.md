# Tern: design and build plan

Tern is an SSH client for iPhone. The name is short for *terminal*, and it is also a small, fast sea bird.

This file is the source of truth for the design. `docs/SECURITY.md` holds the threat model. If the code and this file disagree, one of them has a defect.

## 1. Goals

1. Give full use of a server terminal on a phone, with one hand if necessary.
2. Protect a person who has sensitive servers. Security wins when it conflicts with a feature.
3. Look and behave like an app that Apple could ship: few controls, system components, content first.
4. Install from a link, and update from a button in the app.

### Hard rules

| Rule | Result in the design |
|---|---|
| All data stays on the device. | No iCloud, no account, no analytics, no crash reporting, no backup export. Files are excluded from iCloud device backup. Keychain items use `ThisDeviceOnly`. Copied text is local-only (no Universal Clipboard). |
| The app talks only to the user's servers and to the update page. | The update check is a plain HTTPS GET with no identifiers. It runs only when the user permits it. |
| Fail closed. | A changed host key, an unknown algorithm, a missing passcode or a damaged vault stops the action. There is no "ignore" switch. |
| No home-made cryptography. | CryptoKit, swift-crypto, NIOSSH and OpenBSD code only. |

### Not in version 1

Port forwarding, jump hosts, Mosh, agent forwarding, iCloud sync, RSA keys, a local shell, and an iPad-specific layout. Agent forwarding is a deliberate omission: a hostile server can use a forwarded agent.

## 2. What we learned from other apps

| App | Good | Weak point that we design against |
|---|---|---|
| Termius | Clear host list, gesture input, snippets | Sessions drop in the background; the bar above the keyboard is crowded; SFTP needs a subscription; it needs an account for most value |
| Prompt | Fast text engine, configurable keys | Sync problems |
| Blink | Excellent keyboard support | A steep start for new users |
| SwiftTermApp | Proves SwiftTerm on iOS | Uses libssh2 (C code that parses hostile input) |

Main conclusions:

- iOS suspends an app soon after it leaves the screen. No app can prevent this. So the design makes *resume* instant instead: automatic reconnect plus automatic `tmux` attach.
- The bar above the keyboard must have one row and only the keys that iOS does not have.

## 3. Technology decisions

| Topic | Decision | Reason |
|---|---|---|
| Minimum system | iOS 26.1 | Liquid Glass and ML-KEM in CryptoKit. Built with Xcode 26.6, which is on more GitHub machines than Xcode 27. Such a build also runs on iOS 27. |
| UI | SwiftUI; UIKit only for the terminal view and key input | System look, less code |
| SSH | Apple `swift-nio-ssh` 0.15.5, vendored, with a small patch | Memory-safe Swift, modern algorithms only, maintained by Apple. libssh2 and libssh are C code. |
| Terminal | `SwiftTerm` 1.99.6, vendored, with a small patch | Memory-safe Swift, MIT licence, mature. libghostty is faster, but it is a large non-Swift binary that parses hostile bytes. |
| Project | One checked-in Xcode project with synchronized folders | No project generator, so one tool less in the supply chain |
| Logic | Swift package `Packages/TernKit` | Builds and tests on Linux and macOS without a simulator |
| Concurrency | Swift 6 language mode, complete checking | Data races are compile errors |
| Dependencies | Exact versions, committed `Package.resolved`, GitHub Actions pinned by commit | Supply chain |

### Changes to swift-nio-ssh

Listed in `Vendor/swift-nio-ssh/TERN-PATCHES.md`. In short: hybrid post-quantum key exchange `mlkem768x25519-sha256` (RFC 10042), keyboard-interactive authentication (RFC 4256) for 2FA servers, and encrypted keepalive. All upstream tests must continue to pass.

### Algorithms

| Function | Permitted, in order |
|---|---|
| Key exchange | `mlkem768x25519-sha256`, `curve25519-sha256`, ECDH P-384, P-256, P-521 |
| Host key | Ed25519, ECDSA P-384, P-256, P-521 |
| Cipher | AES-256-GCM, AES-128-GCM |
| User key | Secure Enclave P-256, Ed25519, ECDSA P-256, P-384, P-521. The last four also on an OpenPGP card |

There is no SHA-1, CBC, 3DES, RC4, DSA or DH group 1. AES-GCM is not affected by the Terrapin attack. A very old server cannot connect, and the app says why.

## 4. Structure

```
App/
  Tern.xcodeproj          synchronized folders
  Tern/                   app target
    App/                  entry point, root view, dependency container
    Design/               colours, type, shared components, haptics
    Security/             keychain, Secure Enclave, vault store, app lock, privacy cover
    HardwareKeys/         USB and NFC connection to security keys
    Hosts/  Keys/  Snippets/  Files/  Settings/
    Sessions/             session model, session manager, reconnect, tmux
    Terminal/             SwiftTerm bridge, key bar, gestures, themes
    Updates/              update check and install button
  TernTests/  TernUITests/
Packages/TernKit/
  Sources/TernCore        models, validation, text cleaning, version compare. No I/O.
  Sources/TernKeys        OpenSSH key files, fingerprints, key generation
  Sources/TernCard        OpenPGP application of security keys, without the USB or NFC part
  Sources/CBcryptPBKDF    OpenBSD bcrypt_pbkdf (C, unchanged), for encrypted key files
  Sources/TernSSH         connection, authentication, shell, exec
  Sources/TernSFTP        SFTP version 3 client
Vendor/                   pinned copies of swift-nio-ssh and SwiftTerm with patches
scripts/ci/               release scripts
site/                     install page
```

Dependency direction: `App -> TernCard, TernSFTP, TernSSH, TernKeys -> TernCore`. `TernCore` imports only Foundation.

### Data flow of one session

```
Host record ─┐
Key or password (Keychain, Face ID) ─> SSHConnection ─> PTY shell ─bytes─> SwiftTerm view
KnownHosts ─┘        │                                   <─bytes── key bar, keyboard
                     └─> SFTP channel ─> file browser     (same connection, no second login)
```

Output uses back-pressure. If the phone cannot draw fast enough, the SSH window closes and the server waits. `yes` or `cat /dev/urandom` cannot fill the memory.

## 5. Security design (summary)

Full text: `docs/SECURITY.md`.

- **Keys:** the default new key is P-256 in the Secure Enclave. The private key cannot leave the chip, not even to the app. Each use can require Face ID.
- **Imported keys and passwords:** Keychain, `WhenPasscodeSetThisDeviceOnly`, with user-presence access control.
- **Security keys:** Tern uses the authentication key of the OpenPGP application on a YubiKey, a Ledger or another card. It works over USB-C (CryptoTokenKit) and NFC (CoreNFC). Tern never writes to the device, and it checks that the device has the correct key before it sends the PIN.
- **Ledger has no wireless connection here.** Ledger builds its OpenPGP app without Bluetooth (`ENABLE_BLUETOOTH` is off for all models), so the app is only a USB smart card. Tern cannot change this.
- **Vault:** hosts, snippets, known hosts and key names are one AES-256-GCM file. Its key is in the Keychain behind Face ID or the passcode. App lock is thus cryptographic. It is not only a screen on top of readable data.
- **Host keys:** the first connection shows the SHA-256 fingerprint and asks. A changed key blocks the connection. The user must go to the known-hosts screen and remove the old key on purpose.
- **Terminal:** OSC 52 clipboard reads are always blocked and writes are off by default. A paste with more than one line or with control characters asks first. Titles from the server are cleaned.
- **Screen:** a cover hides the content in the app switcher.
- **Logs:** no secrets, host names or user names in logs.

## 6. User experience

Principles: content first; one main action per screen; a control that is not needed now is not visible; system components before custom ones; glass only on controls, never on content; full Dynamic Type, VoiceOver and Reduce Motion support outside the terminal grid.

### Navigation

A tab bar with three tabs: **Servers**, **Snippets**, **Settings**. Keys and known hosts are in Settings, because they are set-up tasks. When a session is open, a small bar sits above the tab bar (as in Apple Music) with the server name and state. A tap opens the terminal at full screen; a swipe down on the terminal header returns.

### Screens

1. **Welcome** (first start): three short points and one button. If the phone has no passcode, the app explains why it needs one and stops there.
2. **Servers:** search, favourites, groups. A row has a coloured symbol, a name, `user@host`, and a dot if connected. Tap = connect. Swipe = edit or delete. Long press = files, duplicate, copy address.
3. **Server editor:** address, user, sign-in method. Everything else is under "Advanced" (port, tmux, start command). Paste of `ssh user@host -p 2222` fills the form.
4. **First connection:** fingerprint in large readable groups, a short explanation, "Trust and connect" or "Cancel".
5. **Terminal:** black edge to edge; a thin glass header with the server name (tap = session switcher) and one menu; the key bar above the keyboard.
6. **Session switcher:** cards with live text previews; swipe a card to close it; plus button.
7. **Files:** a list like the Files app: breadcrumbs, sort, search, upload, download, rename, delete, new folder, permissions, quick preview, and a text editor for small files.
8. **Snippets:** title and command; `{{name}}` asks for a value at run time. From the terminal, the snippet key opens a small sheet.
9. **Settings:** Security, Appearance, Terminal, Keys, Known Hosts, Updates, About.

### Terminal input

- Key bar (one row, horizontally scrollable): `esc` `ctrl` `alt` `tab` `|` `/` `-` `~`, an arrow pad, snippets, paste, hide keyboard. `ctrl` and `alt` are sticky: one tap = next key, two taps = locked.
- Arrow pad: drag in a direction to send arrows; hold to repeat; the rate increases with distance.
- Pinch = text size. Two-finger tap = paste. Long press = select. Scroll = scrollback, or mouse/arrow events in full-screen programs.
- A hardware keyboard works fully. When one is connected, the key bar hides.
- Smart quotes, autocorrect and automatic capitals are off.

### Sessions

- Many sessions, to the same or different servers. A second terminal and the file browser reuse the open connection.
- States: connecting, waiting for user, connected, reconnecting, ended (with a reason in plain language).
- When the app goes to the background, it asks iOS for the available extra time. When the connection drops, it reconnects at the next foreground entry with exponential delay and jitter.
- With tmux on, the start command is `tmux new-session -A -s <name>`, so the work continues exactly where it stopped. The name is validated and quoted. If `tmux` is not installed, a normal shell starts and the app says so.

## 7. Build and release

```
push / pull request ─> ci.yml
   Linux: TernKit tests + patched NIOSSH tests + real OpenSSH interoperability
   macOS: TernKit tests, app build, unit tests, UI tests with screenshots
push to main ─> release.yml
   build ─> sign (ad hoc) ─> check the signature ─> GitHub release ─> install page (GitHub Pages)
```

- The install link is `itms-services://` with a manifest on GitHub Pages. iOS shows its own dialog and installs.
- Signing works in two ways: (A) App Store Connect API key, or (B) certificate file plus provisioning profile. Without secrets, the release job stops with a clear message and the rest of the pipeline stays green.
- Signing secrets are in a protected GitHub environment that only `main` can use. Pull requests never see them.
- In the app, **Settings > Updates** reads `version.json`, compares build numbers, and opens the install link. The app builds that link from a constant. It never opens a link from the network.

## 8. Tests

| Layer | Test |
|---|---|
| NIOSSH patch | All upstream tests; malformed key exchange data; real OpenSSH with only `mlkem768x25519-sha256` enabled |
| SSH engine | Real `sshd`: each key type, password, keyboard-interactive, wrong password, changed host key, resize, large output, slow reader, server stop |
| SFTP | Real `sftp-server`: list, large upload and download, rename, delete, odd names, permission errors; malformed packets |
| Security keys | A simulated card: each key type, wrong and blocked PIN, wrong device, damaged answers. Real `sshd` with an external signer. USB and NFC need a real iPhone. |
| Keys | Files made by `ssh-keygen`, encrypted and not; damaged files |
| App | Vault round trip, tampered vault, lock timing, snippet expansion, tmux quoting, update compare |
| UI | Main screens in light and dark mode, with screenshots for review |

## 9. Work packages

Each package owns its folders. Only the lead edits shared files (`TernCore`, project file, `App/`) and only the lead commits.

| Package | Owns | Depends on |
|---|---|---|
| Lead | plan, `Vendor/`, `TernCore`, project, `App/`, `Design/`, integration | none |
| Engine | `TernSSH` and tests | `TernCore` |
| Keys and files | `TernKeys`, `CBcryptPBKDF`, `TernSFTP` and tests | `TernCore` |
| Vault | `Security/` and unit tests | `TernCore`, `TernKeys` |
| Terminal | `Terminal/`, `Sessions/` | `TernSSH`, `Security/` contracts |
| Screens | `Hosts/`, `Keys/`, `Snippets/`, `Files/`, `Settings/` | all contracts |
| Release | `.github/`, `scripts/ci/`, `site/`, `Updates/` | none |
| Review | independent security review of everything | all |

Order: contracts and an empty app that compiles in CI, then the packages in parallel, then integration, then review of screenshots and security, then fixes.

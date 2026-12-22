import Crypto
import Foundation
import NIOSSH
import TernCore
import Testing

@testable import TernKeys

@Suite struct PrivateKeyFileTests {
    @Test(arguments: KeyFixture.all)
    func reads(_ fixture: KeyFixture) throws {
        let key = try SoftwareKey(openSSHText: fixture.text, passphrase: fixture.passphrase)
        #expect(key.kind == fixture.kind)
        #expect(key.comment == fixture.comment)
        #expect(key.publicKeyLine == fixture.publicKey)
        #expect(key.fingerprint == fixture.fingerprint)
        #expect(SigningKey(key).publicKeyLine == fixture.publicKey)
        #expect(PublicKeyText.fingerprint(of: fixture.publicKey) == fixture.fingerprint)
    }

    @Test(arguments: RefusedFixture.all)
    func refuses(_ fixture: RefusedFixture) {
        #expect(throws: fixture.error) {
            try SoftwareKey(openSSHText: fixture.text, passphrase: KeyFixture.passphrase)
        }
    }

    @Test(arguments: KeyFixture.all.filter(\.isEncrypted))
    func checksPassphrase(_ fixture: KeyFixture) {
        for missing in [nil, ""] {
            #expect(throws: KeyImportError.passphraseRequired) {
                try SoftwareKey(openSSHText: fixture.text, passphrase: missing)
            }
        }
        for wrong in ["x", "correct horse e", "correct horse é ", String(repeating: "a", count: 5000)] {
            #expect(throws: KeyImportError.wrongPassphrase) {
                try SoftwareKey(openSSHText: fixture.text, passphrase: wrong)
            }
        }
    }

    @Test(arguments: KeyFixture.all.filter { !$0.isEncrypted })
    func toleratesPastedText(_ fixture: KeyFixture) throws {
        let text = fixture.text
        let variants = [
            text + "\n",
            "\n\n  " + text + "  \n\n",
            text.replacingOccurrences(of: "\n", with: "\r\n"),
            text.replacingOccurrences(of: "\n", with: "\r"),
            text.replacingOccurrences(of: "\n", with: "  \n   "),
            text.replacingOccurrences(of: "\n", with: " "),
            "My key:\n" + text + "\nBye",
            "\u{FEFF}" + text,
        ]
        for variant in variants {
            #expect(try SoftwareKey(openSSHText: variant, passphrase: nil).publicKeyLine == fixture.publicKey)
        }
    }

    @Test(arguments: [
        "", " ", "hello", "-----BEGIN ", "-----BEGIN -----", "PuTTY-User-Key-File-3: ssh-ed25519\nEncryption: none",
        "-----BEGIN PUBLIC KEY-----\nAAAA\n-----END PUBLIC KEY-----",
        "---- BEGIN SSH2 ENCRYPTED PRIVATE KEY ----\nAAAA\n---- END SSH2 ENCRYPTED PRIVATE KEY ----",
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPBIFYMNOjjgja38rZ85Hiw8SzXWs2KcdCtFxoRfi4WU",
        String(repeating: "A", count: 200_000),
        "-----BEGIN OPENSSH PRIVATE KEY-----" + String(repeating: "A", count: 200_000)
            + "-----END OPENSSH PRIVATE KEY-----",
    ])
    func refusesOtherText(text: String) {
        #expect(throws: KeyImportError.notAPrivateKey) { try SoftwareKey(openSSHText: text, passphrase: nil) }
    }

    @Test(arguments: [
        "-----BEGIN OPENSSH PRIVATE KEY-----", "-----BEGIN PRIVATE KEY-----\nAAAA",
        "-----BEGIN PRIVATE KEY-----\n-----END PRIVATE KEY-----",
        "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END EC PRIVATE KEY-----",
        "-----BEGIN PRIVATE KEY-----\nMII!\n-----END PRIVATE KEY-----",
        "-----BEGIN PRIVATE KEY-----\nMIID\n-----END PRIVATE KEY-----",
        "-----BEGIN EC PRIVATE KEY-----\nMAA=\n-----END EC PRIVATE KEY-----",
        "-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----",
    ])
    func refusesDamagedBlocks(text: String) {
        #expect(throws: KeyImportError.damaged) { try SoftwareKey(openSSHText: text, passphrase: nil) }
    }

    @Test func ed25519PEMWithPublicKey() throws {
        // PKCS#8 version 2 (RFC 8410, section 10.3), here without attributes. Other libraries write it.
        let key = Curve25519.Signing.PrivateKey()
        func file(publicKey: Data) -> String {
            let der =
                Data([0x30, 0x51, 0x02, 0x01, 0x01, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x04, 0x22, 0x04, 0x20])
                + key.rawRepresentation + Data([0x81, 0x21, 0x00]) + publicKey
            return "-----BEGIN PRIVATE KEY-----\n\(der.base64EncodedString())\n-----END PRIVATE KEY-----"
        }
        let good = try SoftwareKey(openSSHText: file(publicKey: key.publicKey.rawRepresentation), passphrase: nil)
        #expect(good.publicPoint == key.publicKey.rawRepresentation)
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        #expect(throws: KeyImportError.damaged) {
            try SoftwareKey(openSSHText: file(publicKey: other), passphrase: nil)
        }
    }

    @Test func ecdsaPEMWithWrongPublicKey() throws {
        let key = P256.Signing.PrivateKey()
        let other = P256.Signing.PrivateKey().publicKey.x963Representation
        var der = key.derRepresentation
        let range = try #require(der.range(of: key.publicKey.x963Representation))
        #expect(throws: Never.self) { try SoftwareKey(openSSHText: pem(der), passphrase: nil) }
        der.replaceSubrange(range, with: other)
        #expect(throws: KeyImportError.damaged) { try SoftwareKey(openSSHText: pem(der), passphrase: nil) }

        func pem(_ der: Data) -> String {
            "-----BEGIN PRIVATE KEY-----\n\(der.base64EncodedString())\n-----END PRIVATE KEY-----"
        }
    }

    // MARK: The OpenSSH container

    @Test func refusesInconsistentOpenSSHFiles() throws {
        let builder = OpenSSHFileBuilder()
        #expect(try builder.read().publicPoint == builder.key.publicKey.rawRepresentation)

        func expectDamaged(_ change: (inout OpenSSHFileBuilder) -> Void, line: Int = #line) {
            var copy = builder
            change(&copy)
            #expect(
                throws: KeyImportError.damaged, "line \(line)"
            ) { try copy.read() }
        }
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        expectDamaged { $0.outerPublicKey = other }
        expectDamaged { $0.innerPublicKey = other }
        expectDamaged { $0.repeatedPublicKey = other }
        expectDamaged {
            $0.outerPublicKey = other
            $0.innerPublicKey = other
            $0.repeatedPublicKey = other
        }
        expectDamaged { $0.check2 = 8 }
        expectDamaged { $0.keyCount = 0 }
        expectDamaged { $0.keyCount = 2 }
        expectDamaged { $0.keyCount = .max }
        expectDamaged { $0.padding = [1, 2, 3, 4, 5, 7] }
        expectDamaged { $0.padding = [] }
        expectDamaged { $0.trailing = [0] }
        expectDamaged { $0.innerAlgorithm = "ssh-rsa" }
        expectDamaged { $0.kdf = "bcrypt" }
    }

    @Test func acceptsAFullBlockOfPadding() throws {
        // PuTTY writes 1 to 16 bytes of padding, OpenSSH 0 to 15 (or 0 to 7 without encryption).
        var builder = OpenSSHFileBuilder()
        builder.padding += (UInt8(builder.padding.count + 1)...UInt8(builder.padding.count + 8))
        #expect(throws: Never.self) { try builder.read() }
        builder.padding += (UInt8(builder.padding.count + 1)...UInt8(builder.padding.count + 8))
        #expect(throws: KeyImportError.damaged) { try builder.read() }
    }

    @Test func namesUnsupportedKeyTypes() {
        for (algorithm, name) in [
            ("sk-ssh-ed25519@openssh.com", "Ed25519 on a security key"), ("ssh-dss", "DSA"), ("ssh-new", "ssh-new"),
        ] {
            var builder = OpenSSHFileBuilder()
            builder.outerAlgorithm = algorithm
            #expect(throws: KeyImportError.unsupportedAlgorithm(name)) { try builder.read() }
        }
        var builder = OpenSSHFileBuilder()
        builder.outerAlgorithm = "a\u{1b}[31m"
        #expect(throws: KeyImportError.damaged) { try builder.read() }
    }

    @Test func limitsKeyDerivation() {
        func file(rounds: UInt32, salt: [UInt8] = Array(0..<16)) -> OpenSSHFileBuilder {
            var builder = OpenSSHFileBuilder()
            builder.cipher = "aes256-ctr"
            builder.kdf = "bcrypt"
            builder.kdfOptions = sshString(salt) + bigEndian(rounds)
            builder.padToBlock(of: 16)
            return builder
        }
        // The content is not really encrypted, so a permitted number of rounds gives "wrong passphrase".
        #expect(throws: KeyImportError.wrongPassphrase) { try file(rounds: 1).read(passphrase: "x") }
        for rounds in [0, 1025, 0x7fff_ffff, UInt32.max] {
            #expect(throws: KeyImportError.damaged) { try file(rounds: rounds).read(passphrase: "x") }
        }
        #expect(throws: KeyImportError.damaged) { try file(rounds: 1, salt: []).read(passphrase: "x") }
        var builder = file(rounds: 1)
        builder.kdfOptions.append(0)
        #expect(throws: KeyImportError.damaged) { try builder.read(passphrase: "x") }
        builder = file(rounds: 1)
        builder.kdf = "scrypt"
        #expect(throws: KeyImportError.unsupportedCipher("scrypt")) { try builder.read(passphrase: "x") }
    }

    @Test func cleansTheComment() throws {
        var builder = OpenSSHFileBuilder()
        builder.comment = Array("me\u{202E}@\u{1b}host\n".utf8) + [0xff, 0x41]
        builder.padToBlock()
        #expect(try builder.read().comment == "me@host \u{FFFD}A")
    }

    // MARK: Damaged data

    /// A file that is too short must give an error, and must never stop the app.
    @Test(arguments: KeyFixture.all)
    func truncated(_ fixture: KeyFixture) throws {
        let bytes = Array(fixture.text.utf8)
        for count in 0..<bytes.count {
            #expect(throws: KeyImportError.self) {
                try SoftwareKey(openSSHText: String(decoding: bytes[..<count], as: UTF8.self), passphrase: "x")
            }
        }
        let (label, content) = try split(fixture.text)
        for count in 0..<content.count {
            #expect(throws: KeyImportError.self) {
                try SoftwareKey(openSSHText: armored(content[..<count], label: label), passphrase: "x")
            }
        }
    }

    /// Random damage gives an error, or a key that is still consistent. It never gives a different key.
    @Test(arguments: KeyFixture.all)
    func mutated(_ fixture: KeyFixture) throws {
        let (label, content) = try split(fixture.text)
        var random = SeededGenerator(seed: 1)
        for _ in 0..<(fixture.isEncrypted ? 400 : 4000) {
            var bytes = content
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let index = Int.random(in: 0..<bytes.count, using: &random)
                switch Int.random(in: 0..<5, using: &random) {
                case 0: bytes[index] = UInt8.random(in: 0...255, using: &random)
                case 1: bytes[index] ^= 1 << UInt8.random(in: 0..<8, using: &random)
                case 2: bytes.insert(UInt8.random(in: 0...255, using: &random), at: index)
                case 3: bytes[index] = [0, 0x7f, 0x80, 0xff].randomElement(using: &random) ?? 0
                default: if bytes.count > 1 { bytes.remove(at: index) }
                }
            }
            do {
                let key = try SoftwareKey(openSSHText: armored(bytes, label: label), passphrase: fixture.passphrase)
                // Ed25519 in PKCS#8 form holds no public key, so nothing can show a changed private key.
                #expect(key.publicKeyLine == fixture.publicKey || fixture.name == "pkcs8_ed25519")
            } catch {
                // `init` has a typed error, so this is always a `KeyImportError`.
            }
        }
    }

    private func split(_ text: String) throws -> (label: String, content: [UInt8]) {
        let start = try #require(text.range(of: "PRIVATE KEY-----"))
        let label = text[..<start.upperBound].components(separatedBy: "-----BEGIN ").last?.dropLast(5)
        let end = try #require(text.range(of: "-----END", range: start.upperBound..<text.endIndex))
        let base64 = text[start.upperBound..<end.lowerBound].filter { !$0.isNewline }
        return (String(try #require(label)), Array(try #require(Data(base64Encoded: base64))))
    }
}

private func armored(_ content: some Sequence<UInt8>, label: String) -> String {
    "-----BEGIN \(label)-----\n\(Data(content).base64EncodedString())\n-----END \(label)-----\n"
}

private func bigEndian(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }
private func sshString(_ bytes: some Collection<UInt8>) -> [UInt8] { bigEndian(UInt32(bytes.count)) + bytes }

/// Writes an unencrypted Ed25519 file. Each part can be wrong.
private struct OpenSSHFileBuilder {
    let key = Curve25519.Signing.PrivateKey()
    var cipher = "none"
    var kdf = "none"
    var kdfOptions: [UInt8] = []
    var keyCount: UInt32 = 1
    var outerAlgorithm = "ssh-ed25519"
    var innerAlgorithm = "ssh-ed25519"
    var outerPublicKey: Data
    var innerPublicKey: Data
    var repeatedPublicKey: Data
    var check2: UInt32 = 7
    var comment = Array("abc".utf8)
    var padding: [UInt8] = []
    var trailing: [UInt8] = []

    init() {
        outerPublicKey = key.publicKey.rawRepresentation
        innerPublicKey = outerPublicKey
        repeatedPublicKey = outerPublicKey
        padToBlock()
    }

    private var section: [UInt8] {
        bigEndian(7) + bigEndian(check2) + sshString(innerAlgorithm.utf8) + sshString(innerPublicKey)
            + sshString(key.rawRepresentation + repeatedPublicKey) + sshString(comment)
    }

    mutating func padToBlock(of size: Int = 8) {
        padding = (0..<UInt8((size - section.count % size) % size)).map { $0 + 1 }
    }

    func read(passphrase: String? = nil) throws -> SoftwareKey {
        let content =
            Array("openssh-key-v1\0".utf8) + sshString(cipher.utf8) + sshString(kdf.utf8) + sshString(kdfOptions)
            + bigEndian(keyCount) + sshString(sshString(outerAlgorithm.utf8) + sshString(outerPublicKey))
            + sshString(section + padding) + trailing
        return try SoftwareKey(
            openSSHText: armored(content, label: "OPENSSH PRIVATE KEY"), passphrase: passphrase
        )
    }
}

/// The same numbers in each run, so that a failure can be repeated.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}

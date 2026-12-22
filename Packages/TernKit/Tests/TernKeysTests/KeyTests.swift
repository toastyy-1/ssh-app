import CBcryptPBKDF
import Crypto
import Foundation
import NIOSSH
import TernCore
import Testing

@testable import TernKeys

@Suite struct SoftwareKeyTests {
    @Test func generates() throws {
        let key = SoftwareKey.generateEd25519()
        #expect(key.kind == .ed25519)
        #expect(key.comment.isEmpty)
        #expect(key.publicKeyLine != SoftwareKey.generateEd25519().publicKeyLine)
        #expect(throws: Never.self) { try NIOSSHPublicKey(openSSHPublicKey: key.publicKeyLine) }
    }

    @Test(arguments: KeyFixture.all)
    func storageRoundTrip(_ fixture: KeyFixture) throws {
        let key = try SoftwareKey(openSSHText: fixture.text, passphrase: fixture.passphrase)
        let copy = try SoftwareKey(storageRepresentation: key.storageRepresentation)
        #expect(copy.kind == key.kind)
        #expect(copy.publicKeyLine == key.publicKeyLine)
        #expect(copy.storageRepresentation == key.storageRepresentation)
    }

    @Test func refusesDamagedStorage() {
        let good = SoftwareKey.generateEd25519().storageRepresentation
        // Data that is a slice does not start at index 0.
        #expect(throws: Never.self) { try SoftwareKey(storageRepresentation: (Data([9]) + good).dropFirst()) }
        let secret = Array(good.dropFirst(2))
        let bad: [[UInt8]] = [
            [], [1], [1, 1], Array(good.dropLast()), good + [0], [2, 1] + secret, [1, 0] + secret, [1, 3] + secret,
            [1, 255] + secret, [1, 2] + [UInt8](repeating: 0, count: 32), [1, 2] + [UInt8](repeating: 255, count: 32),
        ]
        for bytes in bad {
            #expect(throws: KeyImportError.damaged) { try SoftwareKey(storageRepresentation: Data(bytes)) }
        }
    }
}

@Suite struct PublicKeyTextTests {
    let line = KeyFixture.all[0].publicKey

    @Test func readsALine() {
        #expect(PublicKeyText.algorithm(of: line) == "ssh-ed25519")
        for text in [
            line + " me@host with words", "  " + line + "\t\n", line.replacingOccurrences(of: " ", with: "   "),
        ] {
            #expect(PublicKeyText.normalized(text) == line)
            #expect(PublicKeyText.fingerprint(of: text) == KeyFixture.all[0].fingerprint)
        }
    }

    @Test func refusesDamagedLines() {
        let base64 = String(line.dropFirst("ssh-ed25519 ".count))
        for text in [
            "", "ssh-ed25519", base64, "ssh-rsa " + base64, "ssh-ed25519 AAAA", "ssh-ed25519 " + base64 + "!",
            "ssh-ed25519 " + base64.dropLast(8), line + "\n" + line, "ssh-ed25519\n" + base64,
            "ssh-ed25519 " + String(repeating: "A", count: 100_000), "ssh-ed25519 /////w==",
        ] {
            #expect(PublicKeyText.normalized(text) == nil, "\(text.prefix(60))")
            #expect(PublicKeyText.fingerprint(of: text) == nil)
            #expect(PublicKeyText.algorithm(of: text) == nil)
        }
    }
}

@Suite struct BcryptPBKDFTests {
    /// From the test suites of OpenBSD and of the Python package `bcrypt`.
    @Test(arguments: [
        ("password", "salt", 4, "5bbf0cc293587f1c3635555c27796598d47e579071bf427e9d8fbe842aba34d9"),
        ("password", "\0", 4, "c12b566235eee04c212598970a579a67"),
        ("\0", "salt", 4, "6051be18c2f4f82cbf0efee5471b4bb9"),
        (
            "password", "salt", 8,
            """
            e1367ec5151a33faac4cc1c144cd23fa15d5548493ecc99b9b5d9c0d3b27bec7\
            6227ea66088b849b20ab7aa478010246e74bba51723fefa9f9474d6508845e8d
            """
        ),
    ])
    func knownVectors(password: String, salt: String, rounds: Int, expected: String) {
        var key = [UInt8](repeating: 0, count: expected.count / 2)
        let isDone = key.withUnsafeMutableBytes { key in
            Array(password.utf8).withUnsafeBytes { password in
                Array(salt.utf8).withUnsafeBytes { salt in
                    OpenSSHKeyFile.bcryptPBKDF(passphrase: password, salt: salt, rounds: UInt32(rounds), key: key)
                }
            }
        }
        #expect(isDone)
        #expect(key.map { String(format: "%02x", $0) }.joined() == expected)
    }

    @Test func wipes() {
        var bytes = [UInt8](repeating: 1, count: 100)
        tern_wipe(&bytes, 99)
        #expect(bytes == [UInt8](repeating: 0, count: 99) + [1])
    }
}

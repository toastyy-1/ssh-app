import CryptoKit
import Foundation
import TernCore
import Testing

@testable import Tern

@Suite struct VaultEnvelopeTests {
    private let key = SymmetricKey(size: .bits256)
    private var contents: VaultContents {
        var contents = VaultContents()
        contents.snippets = [Snippet(title: "Disk", command: "df -h")]
        contents.hosts = [Host(name: "Web", endpoint: Endpoint(host: "example.com"), username: "root")]
        return contents
    }

    @Test func roundTrip() throws {
        let contents = contents
        let file = try VaultEnvelope.seal(contents, with: key)
        #expect(try VaultEnvelope.open(file, with: key) == contents)
        #expect(file.prefix(5) == Data("TERN".utf8) + [1])
        #expect(file.range(of: Data("example.com".utf8)) == nil)
    }

    @Test func eachSaveIsDifferent() throws {
        #expect(try VaultEnvelope.seal(contents, with: key) != VaultEnvelope.seal(contents, with: key))
    }

    @Test func anyChangedByteFails() throws {
        let file = try VaultEnvelope.seal(contents, with: key)
        for index in file.indices {
            var changed = file
            changed[index] ^= 0x01
            #expect(throws: VaultEnvelope.OpenError.self, "byte \(index)") {
                try VaultEnvelope.open(changed, with: key)
            }
        }
    }

    @Test func anyShorterOrLongerFileFails() throws {
        let file = try VaultEnvelope.seal(contents, with: key)
        for length in 0..<file.count {
            #expect(throws: VaultEnvelope.OpenError.damaged) { try VaultEnvelope.open(file.prefix(length), with: key) }
        }
        #expect(throws: VaultEnvelope.OpenError.damaged) { try VaultEnvelope.open(file + [0], with: key) }
    }

    @Test func wrongKeyFails() throws {
        let file = try VaultEnvelope.seal(contents, with: key)
        #expect(throws: VaultEnvelope.OpenError.damaged) {
            try VaultEnvelope.open(file, with: SymmetricKey(size: .bits256))
        }
    }

    @Test func newerFormat() throws {
        var file = try VaultEnvelope.seal(contents, with: key)
        file[4] = VaultEnvelope.formatVersion + 1
        #expect(throws: VaultEnvelope.OpenError.newerVersion) { try VaultEnvelope.open(file, with: key) }
        file[4] = 0
        #expect(throws: VaultEnvelope.OpenError.damaged) { try VaultEnvelope.open(file, with: key) }
    }

    @Test func newerContents() throws {
        // A later app can also change the form of the contents. Only the version number must stay readable.
        let json = Data(#"{"version": \#(VaultContents.currentVersion + 1), "hosts": "new form"}"#.utf8)
        let file = try VaultEnvelope.seal(json, with: key)
        #expect(throws: VaultEnvelope.OpenError.newerVersion) { try VaultEnvelope.open(file, with: key) }
    }

    @Test func contentsThatAreNotJSON() throws {
        let file = try VaultEnvelope.seal(Data("hello".utf8), with: key)
        #expect(throws: VaultEnvelope.OpenError.damaged) { try VaultEnvelope.open(file, with: key) }
    }
}

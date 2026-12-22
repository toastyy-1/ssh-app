import Foundation
import Testing

@testable import TernSFTP

@Suite struct RemotePathTests {
    @Test func join() {
        #expect(RemotePath.join("/a", "b") == "/a/b")
        #expect(RemotePath.join("/a/", "b") == "/a/b")
        #expect(RemotePath.join("/", "b") == "/b")
        #expect(RemotePath.join("", "b") == "b")
        #expect(RemotePath.join("/a", "/etc") == "/a/etc")
        // `/` and the combining mark are one Swift character.
        #expect(RemotePath.join("/a/", "\u{301}b").utf8.elementsEqual("/a/\u{301}b".utf8))
        #expect(RemotePath.lastComponent("/a/\u{301}b").utf8.elementsEqual("\u{301}b".utf8))
        #expect(RemotePath.parent("/a/\u{301}b") == "/a")
    }

    @Test(arguments: [
        ("/a/b", "/a", "b"), ("/a/b/", "/a", "b"), ("/a", "/", "a"), ("//a", "/", "a"), ("/a//b", "/a", "b"),
        ("/", "/", "/"), ("///", "/", "/"), ("a", ".", "a"), ("a/", ".", "a"), ("a/b", "a", "b"), ("", ".", ""),
        ("/a/ b ", "/a", " b "), ("/a/..", "/a", ".."),
    ])
    func parentAndLastComponent(path: String, parent: String, last: String) {
        #expect(RemotePath.parent(path) == parent)
        #expect(RemotePath.lastComponent(path) == last)
    }

    @Test(arguments: [
        ("report.pdf", "report.pdf"), ("../../etc/passwd", "etcpasswd"), ("..", "file"), (".", "file"), ("", "file"),
        ("/", "file"), ("...", "file"), (".bashrc", "bashrc"), (" . .x ", "x"), ("a/b", "ab"),
        ("a\0b\u{1b}[31m", "ab[31m"),
        ("photo\u{202E}gpj.exe", "photogpj.exe"), ("\u{200B}\u{FEFF}", "file"), ("a\nb", "ab"), ("名前.txt", "名前.txt"),
        ("CON", "_CON"), ("com1.txt", "_com1.txt"), ("Inbox", "_Inbox"), ("Inbox.txt", "Inbox.txt"),
        ("console", "console"), ("\u{2028}.\u{2029}.", "file"), ("a.tar.gz", "a.tar.gz"),
    ])
    func safeLocalName(name: String, expected: String) {
        #expect(RemotePath.safeLocalName(name) == expected)
    }

    @Test func safeLocalNameLimitsTheLength() {
        let long = RemotePath.safeLocalName(String(repeating: "é", count: 5000) + ".pdf")
        #expect(long.hasSuffix("é.pdf"))
        #expect((190...200).contains(long.utf8.count))
        // One character can have any number of combining marks.
        let marks = RemotePath.safeLocalName("a" + String(repeating: "\u{301}", count: 5000))
        #expect((190...200).contains(marks.utf8.count))
        let ending = RemotePath.safeLocalName("a." + String(repeating: "b", count: 5000))
        #expect((190...200).contains(ending.utf8.count))
    }

    @Test func safeLocalNameIsAlwaysSafe() {
        let parts = ["..", ".", "/", "\0", " ", "a", "\u{202E}", "\u{301}", "\n", "con", "é", "\u{E000}", "\t", "\\"]
        for _ in 0..<20000 {
            let name = (0..<Int.random(in: 0...6)).map { _ in parts.randomElement() ?? "" }.joined()
            let safe = RemotePath.safeLocalName(name)
            let bytes = Array(safe.utf8)
            #expect(
                !bytes.isEmpty && bytes.count <= 200 && bytes.first != UInt8(ascii: "."), "\(name.debugDescription)")
            #expect(!bytes.contains(UInt8(ascii: "/")) && !bytes.contains { $0 < 0x20 }, "\(name.debugDescription)")
        }
    }

    @Test func textOfInvalidBytes() {
        #expect(RemotePath.text(Array("aé😀".utf8)) == "aé😀")
        #expect(RemotePath.text([0x61, 0xff, 0x62]) == "a\u{FFFD}FFb")
        #expect(RemotePath.text([0xf0, 0x9f, 0x98]) == "\u{FFFD}F0\u{FFFD}9F\u{FFFD}98")
        #expect(RemotePath.text([0xc0, 0xaf]) == "\u{FFFD}C0\u{FFFD}AF")
        #expect(throws: SFTPError.self) { try RemotePath.bytes("a\u{FFFD}FFb") }
        #expect(throws: SFTPError.self) { try RemotePath.bytes("a\0b") }
        #expect(throws: SFTPError.self) { try RemotePath.bytes("") }
        for _ in 0..<5000 {
            let bytes = (0..<Int.random(in: 0...12)).map { _ in UInt8.random(in: 0...255) }
            let text = RemotePath.text(bytes)
            // The text is either exact, or it is marked.
            #expect(Array(text.utf8) == bytes || text.unicodeScalars.contains("\u{FFFD}"))
        }
    }
}

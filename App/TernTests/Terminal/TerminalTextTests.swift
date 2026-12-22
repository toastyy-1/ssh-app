import Foundation
import Testing

@testable import Tern

struct PasteEncoderTests {
    private func encode(_ text: String, bracketed: Bool, runs: Bool = false) -> String {
        String(
            decoding: PasteEncoder.bytes(for: text, bracketed: bracketed, runsLastLine: runs), as: UTF8.self)
    }

    @Test func lineBreaksAreCarriageReturns() {
        #expect(encode("a\nb\r\nc", bracketed: false) == "a\rb\rc")
    }

    @Test func pastedTextCannotEndTheBrackets() {
        let text = encode("safe\u{1b}[201~rm -rf /\n", bracketed: true)
        #expect(text == "\u{1b}[200~safe[201~rm -rf /\r\u{1b}[201~")
    }

    @Test func aCommandRunsOutsideTheBrackets() {
        #expect(encode("ls\n", bracketed: true, runs: true) == "\u{1b}[200~ls\u{1b}[201~\r")
        #expect(encode("ls\n", bracketed: false, runs: true) == "ls\r")
        #expect(encode("ls", bracketed: true, runs: true) == "\u{1b}[200~ls\u{1b}[201~")
        #expect(encode("", bracketed: true).isEmpty)
    }
}

struct LinkRequestTests {
    @Test func acceptsWebLinks() {
        #expect(LinkRequest("https://example.com/a?b=c")?.host == "example.com")
        #expect(LinkRequest("HTTP://example.com")?.isEncrypted == false)
        #expect(LinkRequest(" https://example.com ")?.isEncrypted == true)
    }

    @Test(arguments: [
        "", "example.com", "file:///etc/passwd", "tel:123", "ssh://server", "javascript:alert(1)", "https://",
        "itms-services://?action=download-manifest", "https://bank.example@evil.example", "https://a:b@c.example",
        "https://example.com/\u{202e}gpj.exe",
    ]) func refusesOtherLinks(_ link: String) {
        #expect(LinkRequest(link) == nil)
    }

    @Test func refusesVeryLongLinks() {
        #expect(LinkRequest("https://example.com/" + String(repeating: "a", count: 3000)) == nil)
    }

    @Test func showsTheRealNameOfALookalike() {
        // The first letter is Cyrillic.
        let host = LinkRequest("https://\u{0430}pple.com")?.host
        #expect(host == nil || host?.hasPrefix("xn--") == true)
    }
}

struct TerminalThemeTests {
    @Test func themesAreComplete() {
        #expect(Set(TerminalTheme.all.map(\.id)).count == TerminalTheme.all.count)
        for theme in TerminalTheme.all {
            #expect(theme.palette.ansi.count == 16)
            #expect(contrast(theme.palette.background, theme.palette.foreground) >= 4.5, "\(theme.name)")
        }
    }

    @Test func unknownIDGivesTheDefault() {
        #expect(TerminalTheme.named("no such theme").id == TerminalTheme.all[0].id)
        #expect(TerminalTheme.named("nord").name == "Nord")
    }

    /// The contrast of WCAG 2.
    private func contrast(_ first: TerminalTheme.RGB, _ second: TerminalTheme.RGB) -> Double {
        func light(_ color: TerminalTheme.RGB) -> Double {
            func part(_ value: UInt8) -> Double {
                let value = Double(value) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(color.red) + 0.7152 * part(color.green) + 0.0722 * part(color.blue)
        }
        let values = [light(first), light(second)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }
}

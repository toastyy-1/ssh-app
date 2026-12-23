import Foundation
import Testing

@testable import TernCore

@Suite struct HostAddressParserTests {
    typealias Result = HostAddressParser.Result

    @Test(arguments: [
        ("example.com", Result(username: nil, host: "example.com", port: nil)),
        ("  root@10.0.0.1 ", Result(username: "root", host: "10.0.0.1", port: nil)),
        ("a@b.c:2222", Result(username: "a", host: "b.c", port: 2222)),
        ("ssh a@b.c -p 2222", Result(username: "a", host: "b.c", port: 2222)),
        ("ssh -p 2222 -l bob b.c", Result(username: "bob", host: "b.c", port: 2222)),
        ("ssh://a@b.c:22/", Result(username: "a", host: "b.c", port: 22)),
        ("fe80::1%en0", Result(username: nil, host: "fe80::1%en0", port: nil)),
        ("a@[2001:db8::1]:2200", Result(username: "a", host: "2001:db8::1", port: 2200)),
    ])
    func accepts(text: String, expected: Result) {
        #expect(HostAddressParser.parse(text) == expected)
    }

    @Test(arguments: [
        "", "a b", "host:0", "host:70000", "host:22x", "-oProxyCommand=x", "ssh -A a@b", "ssh a@b c", "a@", "@b",
        "exam\u{0440}le.com", "[host]:22", "a\u{202E}b@host", "ssh -p 22 a@b:23", "host..com", "::1:x",
    ])
    func rejects(text: String) {
        #expect(HostAddressParser.parse(text) == nil)
    }
}

@Suite struct UntrustedTextTests {
    @Test func removesEscapesAndOverrides() {
        #expect(UntrustedText.singleLine("a\u{1B}[31mb\u{202E}c\nd\u{200B}") == "a[31mbc d")
        #expect(UntrustedText.multiline("a\r\nb\u{7}") == "a\nb")
    }

    @Test func limitsLengthAlsoForCombiningMarks() {
        #expect(UntrustedText.singleLine(String(repeating: "x", count: 500), limit: 10) == "xxxxxxxxxx…")
        #expect(UntrustedText.singleLine("a" + String(repeating: "\u{301}", count: 900), limit: 10).unicodeScalars.count == 11)
    }

    @Test func pasteReport() {
        #expect(!PasteInspector.inspect("ls -la").needsConfirmation)
        #expect(PasteInspector.inspect("ls\n").lineCount == 2)
        #expect(PasteInspector.inspect("a\rb").lineCount == 2)
        #expect(PasteInspector.inspect("a\u{1B}[201~b").hasControlCharacters)
        #expect(PasteInspector.sanitized("a\u{1B}[201~b\r\nc") == "a[201~b\nc")
        #expect(PasteInspector.sanitized("👩‍👩‍👧") == "👩‍👩‍👧")
        #expect(PasteInspector.visible("a\u{202E}b\u{200B}\n\tc") == "a⟨U+202E⟩b⟨U+200B⟩\n\tc")
    }
}

@Suite struct ShellTextTests {
    @Test func quotes() { #expect(ShellText.quoted("it's; rm -rf /") == "'it'\\''s; rm -rf /'") }

    /// The quote with a combining mark is one `Character`, but the shell sees a quote.
    @Test(arguments: ["\u{301}", "\u{FE0F}", "\u{200D}"])
    func quotesBeforeCombiningMarks(mark: String) throws {
        let hostile = "a'\(mark); echo hacked; '"
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "printf %s " + ShellText.quoted(hostile)]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = try #require(try pipe.fileHandleForReading.readToEnd())
        #expect(output == Data(hostile.utf8))
    }

    @Test(arguments: ["", "-x", "a b", "a;b", "a.b", "a:b", "ä", "$(id)", String(repeating: "a", count: 65)])
    func rejectsTmuxNames(name: String) { #expect(ShellText.tmuxCommand(session: name) == nil) }

    @Test func tmuxCommand() throws {
        #expect(try #require(ShellText.tmuxCommand(session: "main")).contains("tmux new-session -A -s 'main'"))
    }

    @Test func snippetVariables() {
        let template = SnippetTemplate("docker logs {{ name }} --tail {{lines}} # {{name}} {{.ID}} {{")
        #expect(template.variables == ["name", "lines"])
        // A value that looks like a variable is not expanded again.
        #expect(
            template.filled(with: ["name": "{{lines}}", "lines": "5"])
                == "docker logs {{lines}} --tail 5 # {{lines}} {{.ID}} {{")
        #expect(SnippetTemplate("docker ps --format '{{.Names}} {{x}}'").variables == ["x"])
    }
}

@Suite struct VaultContentsTests {
    @Test func hostKeyStatus() {
        var vault = VaultContents()
        let endpoint = Endpoint(host: "Example.com")
        #expect(vault.status(ofHostKey: "ssh-ed25519 A", at: endpoint) == .unknown)
        let known = KnownHost(endpoint: endpoint, algorithm: "ssh-ed25519", publicKey: "ssh-ed25519 A", fingerprint: "")
        vault.knownHosts = [known]
        #expect(vault.status(ofHostKey: "ssh-ed25519 A", at: Endpoint(host: "example.com")) == .trusted)
        #expect(vault.status(ofHostKey: "ecdsa-sha2-nistp256 B", at: endpoint) == .changed(trusted: [known]))
        #expect(vault.status(ofHostKey: "ssh-ed25519 A", at: Endpoint(host: "example.com", port: 2222)) == .unknown)
    }

    @Test func roundTrip() throws {
        var vault = VaultContents()
        vault.hosts = [Host(endpoint: Endpoint(host: "h"), username: "u", authentication: .key(UUID()))]
        vault.snippets = [Snippet(title: "t", command: "c")]
        #expect(try JSONDecoder().decode(VaultContents.self, from: JSONEncoder().encode(vault)) == vault)
    }
}

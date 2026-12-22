import Foundation
import TernSFTP
import Testing

@testable import Tern

@Suite struct FileLogicTests {
    private func file(
        _ name: String, _ kind: RemoteFile.Kind = .file, size: UInt64? = nil, date: TimeInterval? = nil
    ) -> RemoteFile {
        RemoteFile(
            name: name, path: "/home/\(name)", kind: kind, size: size,
            modifiedAt: date.map { Date(timeIntervalSince1970: $0) }
        )
    }

    // MARK: Paths and names

    @Test func pathStack() {
        #expect(PathTrail.stack(for: "/") == [])
        #expect(PathTrail.stack(for: "/home/ana") == ["/home", "/home/ana"])
        #expect(PathTrail.stack(for: "/home/ana/").count == 2)
        #expect(PathTrail.parents(of: "/home/ana") == ["/home", "/"])
        #expect(PathTrail.parents(of: "/") == [])
    }

    @Test(arguments: ["", ".", "..", "a/b", "/", "a\0b", String(repeating: "x", count: 256)])
    func wrongNames(_ name: String) {
        #expect(RemoteName.problem(name) != nil)
    }

    @Test(arguments: ["a", ".hidden", "two words", "…", "ä.txt"])
    func goodNames(_ name: String) {
        #expect(RemoteName.problem(name) == nil)
    }

    @Test func collisionsGetANumber() {
        func free(_ name: String, _ taken: Set<String>) -> String {
            NameCollision.freeName(for: name) { taken.contains($0) }
        }
        #expect(free("notes.txt", []) == "notes.txt")
        #expect(free("notes.txt", ["notes.txt"]) == "notes 2.txt")
        #expect(free("notes.txt", ["notes.txt", "notes 2.txt"]) == "notes 3.txt")
        #expect(free("Makefile", ["Makefile"]) == "Makefile 2")
    }

    @Test func downloadNeverReplacesAFile() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = folder.appending(path: "a.txt")
        try Data("old".utf8).write(to: old)
        let new = folder.appending(path: "download")
        try Data("new".utf8).write(to: new)

        let result = try LocalFiles.moveDownload(new, named: "a.txt", to: folder)
        #expect(result.lastPathComponent == "a 2.txt")
        #expect(try Data(contentsOf: old) == Data("old".utf8))
        #expect(try Data(contentsOf: result) == Data("new".utf8))
    }

    @Test func uploadsKeepBothFiles() {
        let uploads = ["a.txt", "a.txt", "b.txt"].map { Upload(source: URL(filePath: "/tmp/\($0)")) }
        let result = Upload.keepingBoth(uploads, existing: ["a.txt"])
        #expect(result.map(\.remoteName) == ["a 2.txt", "a 3.txt", "b.txt"])
    }

    // MARK: Order

    @Test func foldersFirstAndHiddenFilesLater() {
        let files = [file("b10"), file("b9"), file(".env"), file("z", .directory), file("c", .link)]
        var order = FileOrder()
        #expect(order.apply(to: files).map(\.name) == ["z", "b9", "b10", "c"])
        order.showsHidden = true
        #expect(order.apply(to: files).count == 5)
        order.isReversed = true
        order.showsHidden = false
        #expect(order.apply(to: files).map(\.name) == ["z", "c", "b10", "b9"])
    }

    @Test func sizeAndDateOrder() {
        let files = [
            file("small", size: 1, date: 30), file("large", size: 9, date: 10), file("unknown"),
            file("b", .directory, size: 1), file("a", .directory, size: 99),
        ]
        #expect(
            FileOrder(field: .size).apply(to: files).map(\.name) == ["a", "b", "large", "small", "unknown"])
        #expect(
            FileOrder(field: .date).apply(to: files).map(\.name) == ["a", "b", "small", "large", "unknown"])
        #expect(
            FileOrder(field: .size, isReversed: true).apply(to: files).map(\.name)
                == ["a", "b", "unknown", "small", "large"])
    }

    @Test func searchInFolder() {
        #expect(FileOrder().apply(to: [file("Notes"), file("log")], matching: "note").map(\.name) == ["Notes"])
    }

    // MARK: Permissions

    @Test(
        arguments: [
            (0o755, "rwxr-xr-x", "755"), (0o644, "rw-r--r--", "644"), (0o000, "---------", "000"),
            (0o4755, "rwsr-xr-x", "4755"), (0o2644, "rw-r-Sr--", "2644"), (0o1777, "rwxrwxrwt", "1777"),
            (0o007, "------rwx", "007"),
        ] as [(UInt16, String, String)])
    func permissionText(_ value: UInt16, _ text: String, _ octal: String) {
        let bits = PermissionBits(value)
        #expect(bits.text == text)
        #expect(bits.octal == octal)
        #expect(PermissionBits(octal: octal) == bits)
    }

    @Test(arguments: ["", "75", "888", "75a", "17777", "-755", "+75", "７５５"])
    func wrongOctal(_ text: String) {
        #expect(PermissionBits(octal: text) == nil)
    }

    @Test func permissionSwitches() {
        var bits = PermissionBits(0o4600)
        bits[.group, .read] = true
        bits[.owner, .write] = false
        #expect(bits.rawValue == 0o4440)
        #expect(bits[.owner, .read])
        #expect(!bits[.others, .execute])
        #expect(PermissionBits(0xFFFF).rawValue == 0o7777)
    }

    // MARK: Text

    @Test func windowsLineEndingsSurviveAnEdit() throws {
        let data = Data("a\r\nb\r\n".utf8)
        var file = try #require(TextFile(data))
        #expect(file.text == "a\nb\n")
        #expect(file.data == data)
        file.text += "c\n"
        #expect(file.data == Data("a\r\nb\r\nc\r\n".utf8))
    }

    @Test(arguments: ["", "a", "a\nb", "a\r\nb\nc", "a\rb", "\u{FEFF}x", "ä\n"])
    func textIsUnchangedWithoutAnEdit(_ text: String) throws {
        let data = Data(text.utf8)
        #expect(try #require(TextFile(data)).data == data)
    }

    @Test func binaryDataIsNotText() {
        #expect(TextFile(Data([0x61, 0x00])) == nil)
        #expect(TextFile(Data([0xFF, 0xFE, 0x61])) == nil)
        #expect(!TextFile.looksLikeText(Data([0x7F, 0x45, 0x4C, 0x46, 0x00])))
        // The end cuts `ä` in the middle.
        #expect(TextFile.looksLikeText(Data([0x61, 0xC3])))
        #expect(TextFile.looksLikeText(Data()))
    }

    // MARK: Preview

    @Test(arguments: [
        ("photo.JPG", PreviewKind.image), ("paper.pdf", .pdf), ("readme.txt", .text), ("logo.svg", .text),
        ("index.html", .text), ("app.ts", .text), ("server.key", .text), ("backup.zip", .unsupported),
        ("Makefile", .unknown), ("app.log.1", .unknown),
    ])
    func previewKinds(_ name: String, _ kind: PreviewKind) {
        #expect(PreviewKind(name: name) == kind)
    }

    @Test func previewOfTextNeverKeepsAnActiveFileType() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appending(path: "index.html")
        try Data("<img src=x>".utf8).write(to: page)
        let copy = try await PreviewCopy.prepare(page, kind: .text)
        #expect(copy.lastPathComponent == "index.html.txt")

        let binary = folder.appending(path: "data")
        try Data([0, 1, 2]).write(to: binary)
        await #expect(throws: MessageError.self) { try await PreviewCopy.prepare(binary, kind: .unknown) }
    }

    @Test func deleteTextNamesFolders() {
        #expect(DeleteText.title(for: [file("a")]) == "Delete “a”?")
        #expect(!DeleteText.message(for: [file("a")]).contains("everything in it"))
        #expect(DeleteText.message(for: [file("a", .directory)]).contains("everything in it"))
        #expect(DeleteText.message(for: [file("a"), file("b", .directory)]).contains("everything in it"))
    }

    @Test func namesFromTheServerAreCleaned() {
        #expect(file("invoice\u{202E}fdp.exe").shownName == "invoicefdp.exe")
        #expect(file("\u{200B}").shownName == "(no visible name)")
    }
}

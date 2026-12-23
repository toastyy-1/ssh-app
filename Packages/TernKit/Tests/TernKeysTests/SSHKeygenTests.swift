import Foundation
import TernCore
import Testing

@testable import TernKeys

private let tool: String? = [ProcessInfo.processInfo.environment["TERN_SSH_KEYGEN"], "/usr/bin/ssh-keygen"]
    .compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }

/// Compares with the real `ssh-keygen`. Set `TERN_SSH_KEYGEN` to use a specific version.
@Suite(.enabled(if: tool != nil)) struct SSHKeygenTests {
    @Test(arguments: [("ed25519", 256), ("ecdsa", 256), ("ecdsa", 384), ("ecdsa", 521)], ["", "pass word"])
    func readsNewKeys(type: (String, Int), passphrase: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tern-keys-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "key").path

        // Several keys: about 1 of 256 ECDSA keys starts with a zero byte, which the file does not hold.
        for index in 0..<(passphrase.isEmpty ? 20 : 2) {
            let path = file + "\(index)"
            try run("-q", "-t", type.0, "-b", "\(type.1)", "-N", passphrase, "-a", "4", "-C", "a b", "-f", path)
            let key = try SoftwareKey(
                openSSHText: String(contentsOfFile: path, encoding: .utf8),
                passphrase: passphrase.isEmpty ? nil : passphrase
            )
            let publicFile = try String(contentsOfFile: path + ".pub", encoding: .utf8)
            #expect(key.comment == "a b")
            #expect(key.publicKeyLine + " a b\n" == publicFile)
            #expect(try run("-lf", path + ".pub").split(separator: " ")[1] == key.fingerprint)
        }
    }

    @discardableResult private func run(_ arguments: String...) throws -> String {
        let tool = try #require(tool)
        #if os(Linux)
        // On Linux, `Process.waitUntilExit()` can wait forever if other tests start processes at the same time.
        let command = ([tool] + arguments).map(ShellText.quoted).joined(separator: " ")
        let stream = try #require(popen(command, "r"))
        var output: [UInt8] = []
        while case let byte = fgetc(stream), byte != EOF { output.append(UInt8(truncatingIfNeeded: byte)) }
        #expect(pclose(stream) == 0)
        return String(decoding: output, as: UTF8.self)
        #else
        // Swift does not permit `popen` on Apple systems.
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(decoding: output, as: UTF8.self)
        #endif
    }
}

import Foundation
import Synchronization

struct ToolError: Error, CustomStringConvertible {
    let description: String
}

/// A program that a test started.
///
/// This does not use `Process` of Foundation. That class finds the end of a program when an inherited socket closes.
/// But `sshd` closes all inherited files when it starts, and then `Process` blocks the thread that watches all
/// programs until `sshd` ends.
final class ChildProcess: Sendable {
    let processID: pid_t
    private let status = Mutex<Int32?>(nil)

    /// Output and error output go to the file `output`, and the input comes from the file `input`.
    init(_ path: String, _ arguments: [String], input: String = "/dev/null", output: String) throws {
        #if canImport(Darwin)
        var actions: posix_spawn_file_actions_t?
        #else
        var actions = posix_spawn_file_actions_t()
        #endif
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, input, O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, output, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)

        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { for argument in argv { free(argument) } }
        var processID: pid_t = 0
        let error = posix_spawn(&processID, path, &actions, nil, &argv, environ)
        guard error == 0 else { throw ToolError(description: "\(path): \(String(cString: strerror(error)))") }
        self.processID = processID
    }

    var isRunning: Bool { collect(WNOHANG) == nil }

    /// Blocks the thread.
    @discardableResult
    func waitUntilExit() -> Int32 { collect(0) ?? -1 }

    /// After the system reported the end of a program, another one can get its number. So ask only once.
    private func collect(_ options: Int32) -> Int32? {
        status.withLock { status in
            if status != nil { return status }
            var raw: Int32 = 0
            var result: pid_t
            repeat { result = waitpid(processID, &raw, options) } while result == -1 && errno == EINTR
            guard result != 0 else { return nil }
            // The exit code, or the number of the signal plus 128, like a shell does it.
            status = raw & 0x7f == 0 ? (raw >> 8) & 0xff : 128 + (raw & 0x7f)
            return status
        }
    }
}

/// Runs a short program and waits for it.
@discardableResult
func runTool(_ path: String, _ arguments: [String], input: String = "") throws -> (status: Int32, output: String) {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("tern-tool-\(UUID().uuidString)").path
    defer {
        try? FileManager.default.removeItem(atPath: base + ".in")
        try? FileManager.default.removeItem(atPath: base + ".out")
    }
    try input.write(toFile: base + ".in", atomically: true, encoding: .utf8)
    let status = try ChildProcess(path, arguments, input: base + ".in", output: base + ".out").waitUntilExit()
    return (status, try String(contentsOfFile: base + ".out", encoding: .utf8))
}

import Foundation
import NIOCore
import NIOPosix
import Testing

/// The `sshd` program that the tests use.
struct SSHD: Sendable {
    let path: String
    /// Major and minor version, for example 9.6. Zero if it is not known.
    let version: Double

    /// `TERN_SSHD`, or the first of the usual places. Set the variable to test another version.
    static let current: SSHD? = {
        let candidates = [
            ProcessInfo.processInfo.environment["TERN_SSHD"],
            "/tmp/claude-0/s/473437363205/scratchpad/ossh/inst/sbin/sshd", "/usr/sbin/sshd",
        ]
        guard let path = candidates.compactMap(\.self).first(where: FileManager.default.isExecutableFile) else {
            return nil
        }
        let text = (try? runTool(path, ["-V"]).output) ?? ""
        let digits = text.split(separator: "OpenSSH_").last.map { $0.prefix { $0.isNumber || $0 == "." } } ?? ""
        return SSHD(path: path, version: Double(digits) ?? 0)
    }()

    static var isAvailable: Bool { current != nil }
    static var hasHybridKeyExchange: Bool { (current?.version ?? 0) >= 9.9 }
    static var isRoot: Bool { geteuid() == 0 }
    /// Only root can create a user and check passwords. The tests know only the Linux tools for this.
    static var canCreateUsers: Bool {
        #if os(Linux)
        isAvailable && isRoot && FileManager.default.isExecutableFile(atPath: "/usr/sbin/useradd")
        #else
        false
        #endif
    }
    static var hasPAM: Bool {
        guard canCreateUsers, let current else { return false }
        return FileManager.default.fileExists(atPath: "/etc/pam.d/sshd")
            && (try? runTool(current.path, ["-T", "-f", "/dev/null", "-o", "UsePAM=yes"]))?.output
                .contains("Unsupported") == false
    }
}

/// A real OpenSSH server on a random port of this computer. Use it through ``withServer(_:hostKeyTypes:_:)``.
final class SSHServer: Sendable {
    let port: Int
    let directory: URL
    let user = NSUserName()
    private let process: ChildProcess

    private init(port: Int, directory: URL, process: ChildProcess) {
        self.port = port
        self.directory = directory
        self.process = process
    }

    /// The text that the server wrote to its log.
    var log: String {
        (try? String(contentsOf: directory.appendingPathComponent("log"), encoding: .utf8)) ?? ""
    }

    /// All processes that the server started: one or more for each connection.
    func sessionProcesses() throws -> [Int32] {
        let table = try runTool("/bin/ps", ["-axo", "pid=,ppid="]).output.split(separator: "\n").map { line in
            line.split(separator: " ").compactMap { Int32($0) }
        }
        var found: [Int32] = []
        var parents = [process.processID]
        while let parent = parents.popLast() {
            let children = table.filter { $0.count == 2 && $0[1] == parent }.map { $0[0] }
            found += children
            parents += children
        }
        return found
    }

    func signalSessions(_ signal: Int32) throws {
        for process in try sessionProcesses() { kill(process, signal) }
    }

    fileprivate func stop() {
        // The main process does not stop its children, so collect them first.
        let children = (try? sessionProcesses()) ?? []
        for process in [process.processID] + children { kill(process, SIGKILL) }
        process.waitUntilExit()
        try? FileManager.default.removeItem(at: directory)
    }

    fileprivate static func start(
        _ options: [String], hostKeyTypes: [String], authorizedKeys: String
    ) async throws -> SSHServer {
        let sshd = try #require(SSHD.current)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tern-sshd-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try authorizedKeys.write(
            to: directory.appendingPathComponent("authorized_keys"), atomically: true, encoding: .utf8)
        for type in hostKeyTypes {
            let path = directory.appendingPathComponent("host_\(type)").path
            let result = try runTool(keygenPath(for: sshd), ["-q", "-t", type, "-N", "", "-f", path])
            guard result.status == 0 else { throw ToolError(description: result.output) }
        }
        if sshd.path == "/usr/sbin/sshd", SSHD.isRoot {
            // Linux distributions create this at boot. A container does not have it.
            try? FileManager.default.createDirectory(atPath: "/run/sshd", withIntermediateDirectories: true)
        }

        // Another process can take the port between the check and the start. Then try again.
        for _ in 0..<5 {
            let port = try await freePort()
            if let process = try await launch(sshd, options, hostKeyTypes, directory, port) {
                return SSHServer(port: port, directory: directory, process: process)
            }
        }
        let log = (try? String(contentsOf: directory.appendingPathComponent("log"), encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: directory)
        throw ToolError(description: "sshd does not start: \(log)")
    }

    private static func keygenPath(for sshd: SSHD) -> String {
        let sibling = URL(fileURLWithPath: sshd.path).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("bin/ssh-keygen").path
        return FileManager.default.isExecutableFile(atPath: sibling) ? sibling : "/usr/bin/ssh-keygen"
    }

    private static func launch(
        _ sshd: SSHD, _ options: [String], _ hostKeyTypes: [String], _ directory: URL, _ port: Int
    ) async throws -> ChildProcess? {
        var lines = options
        // sshd uses the first value of an option, so the options of the test come first.
        lines += [
            "Port \(port)", "ListenAddress 127.0.0.1", "PidFile none", "UsePAM no", "StrictModes no",
            "LogLevel VERBOSE", "PermitRootLogin yes", "PasswordAuthentication no",
            "KbdInteractiveAuthentication no", "MaxStartups 100", "UseDNS no",
            "Subsystem sftp internal-sftp",
            "Subsystem echo /bin/cat",
            "Subsystem big head -c 52428800 /dev/zero",
        ]
        if SSHD.isRoot {
            // The server reads a key file as the user who signs in, and a temporary user cannot enter our folder.
            lines += [
                "AuthorizedKeysFile none", "AuthorizedKeysCommandUser root",
                "AuthorizedKeysCommand /bin/cat \(directory.path)/authorized_keys",
            ]
        } else {
            lines.append("AuthorizedKeysFile \(directory.path)/authorized_keys")
        }
        lines += hostKeyTypes.map { "HostKey \(directory.path)/host_\($0)" }
        // Newer servers refuse a client for some seconds after a failed sign-in.
        if sshd.version >= 9.8 { lines.append("PerSourcePenalties no") }
        let configuration = directory.appendingPathComponent("sshd_config")
        try lines.joined(separator: "\n").write(to: configuration, atomically: true, encoding: .utf8)

        let logFile = directory.appendingPathComponent("log")
        let process = try ChildProcess(sshd.path, ["-D", "-e", "-f", configuration.path], output: logFile.path)
        let isReady = await eventually(within: .seconds(20)) {
            guard process.isRunning else { return true }
            return (try? String(contentsOf: logFile, encoding: .utf8).contains("Server listening on")) ?? false
        }
        if isReady, process.isRunning { return process }
        kill(process.processID, SIGKILL)
        process.waitUntilExit()
        return nil
    }
}

/// A port on which nothing listens now.
func freePort() async throws -> Int {
    let channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
        .bind(host: "127.0.0.1", port: 0).get()
    let port = try #require(channel.localAddress?.port)
    try await channel.close()
    return port
}

/// Checks a condition again and again until it is true. Returns false after the time limit.
func eventually(within limit: Duration, _ condition: () async throws -> Bool) async rethrows -> Bool {
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
        if try await condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return try await condition()
}

/// Fails the test if the condition does not become true within ten seconds.
func expectEventually(
    sourceLocation: SourceLocation = #_sourceLocation, _ condition: () async throws -> Bool
) async rethrows {
    let isTrue = try await eventually(within: .seconds(10), condition)
    #expect(isTrue, sourceLocation: sourceLocation)
}

/// Starts a server, runs the body, and always stops the server.
func withServer(
    _ options: [String] = [], hostKeyTypes: [String] = ["ed25519"], authorizedKeys: [String] = [TestKeys.ed25519.line],
    _ body: (SSHServer) async throws -> Void
) async throws {
    let server = try await SSHServer.start(
        options, hostKeyTypes: hostKeyTypes, authorizedKeys: authorizedKeys.joined(separator: "\n") + "\n")
    defer { server.stop() }
    do {
        try await body(server)
    } catch {
        // The log of the server tells in most cases why a test failed.
        Issue.record("\(error)\n\(server.log.suffix(3000))")
    }
}

/// A user of this Linux computer with a password. It exists only while the body runs.
func withTemporaryUser(_ body: (_ name: String, _ password: String) async throws -> Void) async throws {
    let name = "tern\(UInt32.random(in: 100_000...999_999))"
    let password = UUID().uuidString
    let created = try runTool("/usr/sbin/useradd", ["--create-home", "--shell", "/bin/sh", name])
    guard created.status == 0 else { throw ToolError(description: created.output) }
    defer { _ = try? runTool("/usr/sbin/userdel", ["--remove", "--force", name]) }
    let changed = try runTool("/usr/sbin/chpasswd", [], input: "\(name):\(password)\n")
    guard changed.status == 0 else { throw ToolError(description: changed.output) }
    try await body(name, password)
}

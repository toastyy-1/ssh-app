#if DEBUG
/// The text of the demo server. Lines are at most 46 characters, so that they fit on an iPhone.
nonisolated enum DemoScreen {
    private static let reset = "\u{1b}[0m"

    private static func color(_ code: String, _ text: String) -> String { "\u{1b}[\(code)m\(text)\(reset)" }

    private static func lines(_ lines: [String]) -> String { lines.map { $0 + "\r\n" }.joined() }

    static func prompt(user: String, host: String) -> String {
        let name = host.split(separator: ".").first.map(String.init) ?? host
        return color("1;32", "\(user)@\(name)") + " " + color("1;34", "~/tern") + " " + color("35", "❯") + " "
    }

    static func start(prompt: String) -> String {
        lines([
            "Welcome to Ubuntu 26.04 LTS",
            color("2", "Last login: Mon Dec 21 09:41:07 2026"),
            "",
        ])
            + prompt + "ls\r\n" + files
            + prompt + "git status\r\n" + gitStatus
            + prompt + "htop\r\n" + processes
            + prompt
    }

    static let files = lines([
        color("1;34", "Sources") + "  " + color("1;34", "Tests") + "  Package.swift  README.md",
        color("1;32", "deploy.sh") + "  " + color("1;36", "current") + "  " + color("1;31", "backup.tar.gz"),
    ])

    static let gitStatus = lines([
        "On branch " + color("1;36", "main"),
        "Changes to be committed:",
        color("32", "  modified:   Sources/Server.swift"),
        "Changes not staged for commit:",
        color("31", "  modified:   README.md"),
        "",
    ])

    static let processes: String = {
        func meter(_ name: String, _ filled: Int, _ code: String, _ value: String) -> String {
            color("36", name) + "[" + color(code, String(repeating: "|", count: filled))
                + String(repeating: " ", count: 24 - filled) + color("2", value) + "]"
        }
        return lines([
            meter("CPU ", 9, "32", "37.5%"),
            meter("Mem ", 14, "33", "4.6G "),
            meter("Swp ", 1, "31", "0.1G "),
            color("30;42", "  PID USER      CPU%  MEM%  COMMAND            "),
            " 1284 " + color("36", "postgres") + "  12.4   8.1  postgres",
            " 2071 " + color("36", "www") + "        7.9   3.2  nginx: worker",
            color("30;46", " 3390 deploy     4.2   1.7  swift run server   "),
            " 3412 " + color("36", "root") + "       0.3   0.1  sshd",
            "",
        ])
    }()
}
#endif

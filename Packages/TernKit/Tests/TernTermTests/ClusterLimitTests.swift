import Foundation
import Testing
import TernTerm

#if canImport(Darwin)
import Darwin
#endif

private final class SilentDelegate: TerminalDelegate {
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}

/// The memory of this process in bytes.
private func usedMemory() -> Int {
    #if canImport(Darwin)
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Int(info.resident_size) : 0
    #else
    let fields = (try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8))?.split(separator: " ") ?? []
    return fields.count > 1 ? (Int(fields[1]) ?? 0) * 4096 : 0
    #endif
}

/// A server can send one letter and then thousands of characters that join it.
@Suite(.serialized, .timeLimit(.minutes(1))) struct ClusterLimitTests {
    @Test(arguments: [
        ("combining marks", "a", "\u{301}"),
        ("tag characters", "🏴", "\u{E0061}"),
        ("Hangul", "\u{1100}", "\u{1100}"),
        ("joined emoji", "👩", "\u{200D}👩"),
    ])
    func longChainsUseLittleMemory(_ name: String, _ first: String, _ next: String) {
        let delegate = SilentDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 80, rows: 24))
        let before = usedMemory()
        let count = 200_000 / next.utf8.count
        terminal.feed(text: first + String(repeating: next, count: count))
        // Other tests use memory at the same time, so there is much room. Without the limit this needs many gigabytes.
        #expect(usedMemory() - before < 300_000_000)

        for row in 0..<24 {
            for column in 0..<80 {
                guard let cell = terminal.getCharData(col: column, row: row) else { continue }
                #expect(terminal.getText(for: cell).unicodeScalars.count <= 16)
            }
        }
    }

    /// The limit must not change real text.
    @Test(arguments: ["👩🏽‍❤️‍💋‍👨🏿", "👨🏽‍👩🏽‍👧🏽‍👦🏽", "🏴󠁧󠁢󠁥󠁮󠁧󠁿", "ệ", "한", "क्षि"])
    func realClustersStayComplete(_ text: String) throws {
        let delegate = SilentDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 80, rows: 24))
        let decomposed = text.decomposedStringWithCanonicalMapping
        terminal.feed(text: decomposed)
        let cell = try #require(terminal.getCharData(col: 0, row: 0))
        #expect(terminal.getText(for: cell).unicodeScalars.elementsEqual(decomposed.unicodeScalars))
    }
}

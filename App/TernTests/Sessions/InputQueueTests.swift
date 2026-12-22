import Testing

@testable import Tern

@MainActor
struct InputQueueTests {
    @Test func keepsTheOrder() async throws {
        let queue = InputQueue()
        var written: [UInt8] = []
        let writer = Task {
            await queue.drain { bytes in
                // A slow network.
                try? await Task.sleep(for: .milliseconds(1))
                written += bytes
            }
        }
        let expected = (0..<200).map { UInt8($0) }
        for byte in expected {
            queue.append([byte])
            if byte % 20 == 0 { await Task.yield() }
        }
        await eventually("All bytes") { written.count == expected.count }
        #expect(written == expected)
        queue.finish()
        await writer.value
    }

    @Test func refusesTooMuchAsAWhole() {
        let queue = InputQueue()
        #expect(queue.append([UInt8](repeating: 0, count: InputQueue.limit)))
        #expect(!queue.append([1]))
    }

    @Test func secondTmuxSessionGetsItsOwnName() {
        #expect(TmuxName.firstFree("main", used: []) == "main")
        #expect(TmuxName.firstFree("main", used: ["main"]) == "main-2")
        #expect(TmuxName.firstFree("main", used: ["main", "main-2"]) == "main-3")
    }
}

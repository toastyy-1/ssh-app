import Foundation
import TernCore
import Testing

@testable import Tern

@MainActor
struct QuestionQueueTests {
    private let queue = QuestionQueue(pause: .zero)
    private let owner = UUID()

    private func ask(_ host: Host = .sample(), owner: UUID? = nil) -> Task<SessionQuestion.Answer?, Never> {
        Task { await queue.ask(.password(isRetry: false), host: host, owner: owner ?? self.owner) }
    }

    @Test func showsOneQuestionAfterTheOther() async {
        let first = Host.sample()
        let second = Host.sample()
        let firstTask = ask(first)
        await eventually("First question") { queue.current?.host.id == first.id }
        let secondTask = ask(second)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(queue.current?.host.id == first.id)

        queue.current?.answer(.password("one", save: false))
        #expect(await firstTask.value == .password("one", save: false))
        await eventually("Second question") { queue.current?.host.id == second.id }
        queue.current?.answer(.password("two", save: false))
        #expect(await secondTask.value == .password("two", save: false))
        #expect(queue.current == nil)
    }

    @Test func aSecondAnswerHasNoEffect() async {
        let task = ask()
        await eventually("Question") { queue.current != nil }
        let question = queue.current
        question?.answer(.trust)
        question?.answer(nil)
        #expect(await task.value == .trust)
    }

    @Test func closingTheSheetCancels() async {
        let task = ask()
        await eventually("Question") { queue.current != nil }
        queue.cancelCurrent()
        #expect(await task.value == nil)
    }

    @Test func cancelsOnlyTheQuestionsOfOneConnection() async {
        let other = UUID()
        let mine = ask()
        await eventually("Question") { queue.current != nil }
        let kept = Host.sample()
        let theirs = ask(kept, owner: other)
        try? await Task.sleep(for: .milliseconds(20))
        queue.cancel(owner: owner)
        #expect(await mine.value == nil)
        await eventually("The other question") { queue.current?.host.id == kept.id }
        queue.current?.answer(.trust)
        #expect(await theirs.value == .trust)
    }
}

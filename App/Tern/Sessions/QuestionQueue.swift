import Foundation
import Observation
import TernCore
import TernSSH

/// Shows the questions of all connections one after the other.
@Observable
final class QuestionQueue {
    /// The question that the UI shows now.
    private(set) var current: SessionQuestion?

    private struct Entry {
        let question: SessionQuestion
        let owner: UUID
        let continuation: CheckedContinuation<SessionQuestion.Answer?, Never>
    }

    @ObservationIgnored private var waiting: [Entry] = []
    @ObservationIgnored private var isPausing = false
    /// The time between two sheets. SwiftUI must finish the first dismissal, or it can drop the second sheet or
    /// report the dismissal of the first sheet as a cancellation of the second.
    @ObservationIgnored private let pause: Duration

    init(pause: Duration = .milliseconds(600)) {
        self.pause = pause
    }

    /// Waits for the answer of the user. Nil = cancelled.
    /// - Parameter owner: the connection that asks. See ``cancel(owner:)``.
    func ask(_ kind: SessionQuestion.Kind, host: Host, owner: UUID) async -> SessionQuestion.Answer? {
        let id = UUID()
        return await withCheckedContinuation { continuation in
            let question = SessionQuestion(id: id, host: host, kind: kind) { [weak self] answer in
                self?.finish(id, with: answer)
            }
            waiting.append(Entry(question: question, owner: owner, continuation: continuation))
            showNext()
        }
    }

    /// The user closed the sheet without an answer.
    func cancelCurrent() {
        if let current { finish(current.id, with: nil) }
    }

    /// The connection is gone, so nobody waits for its answers.
    func cancel(owner: UUID) {
        for entry in waiting where entry.owner == owner {
            finish(entry.question.id, with: nil)
        }
    }

    private func finish(_ id: UUID, with answer: SessionQuestion.Answer?) {
        guard let index = waiting.firstIndex(where: { $0.question.id == id }) else { return }
        let entry = waiting.remove(at: index)
        if current?.id == id {
            current = nil
            if !waiting.isEmpty { pauseThenShowNext() }
        }
        entry.continuation.resume(returning: answer)
    }

    private func showNext() {
        guard current == nil, !isPausing else { return }
        current = waiting.first?.question
    }

    private func pauseThenShowNext() {
        isPausing = true
        Task {
            try? await Task.sleep(for: pause)
            isPausing = false
            showNext()
        }
    }
}

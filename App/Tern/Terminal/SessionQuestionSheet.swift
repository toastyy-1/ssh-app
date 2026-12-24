import SwiftUI
import TernCore
import TernSSH

/// A question from a connection. `sessionQuestions()` shows it. A swipe down is the same as "Cancel".
struct SessionQuestionSheet: View {
    let question: SessionQuestion

    var body: some View {
        NavigationStack {
            switch question.kind {
            case .trustNewHost(let key):
                TrustHostView(host: question.host, key: key, answer: question.answer)
            case .hostKeyChanged(let key, let trusted):
                HostKeyChangedView(host: question.host, key: key, trusted: trusted, answer: question.answer)
            case .password(let isRetry):
                PasswordQuestionView(host: question.host, isRetry: isRetry, answer: question.answer)
            case .challenge(let challenge):
                ChallengeView(host: question.host, challenge: challenge, answer: question.answer)
            case .hardwareKey(let request):
                HardwareKeyQuestionView(host: question.host, request: request, answer: question.answer)
            }
        }
    }
}

/// The large symbol, the title and the server at the top of each question.
struct QuestionHeader: View {
    let symbol: String
    let title: LocalizedStringKey
    let host: Host
    var color = Color.accentColor

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(color)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: host.address)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// A main button that is as wide as the sheet.
struct WideButton: View {
    let title: LocalizedStringKey
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
        }
        .controlSize(.large)
    }
}

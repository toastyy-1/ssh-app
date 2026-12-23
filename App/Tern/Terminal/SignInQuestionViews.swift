import SwiftUI
import TernCore
import TernSSH

struct PasswordQuestionView: View {
    let host: Host
    let isRetry: Bool
    let answer: @MainActor (SessionQuestion.Answer?) -> Void

    @State private var password = ""
    @State private var saves = false
    @FocusState private var isFocused: Bool

    /// A server that uses a key has no place for a saved password.
    private var canSave: Bool {
        if case .key = host.authentication { false } else { true }
    }

    var body: some View {
        Form {
            Section {
                QuestionHeader(symbol: "key.horizontal", title: "Enter the password", host: host)
            }
            .listRowBackground(Color.clear)
            Section {
                SecureField("Password", text: $password)
                    // With `.password`, iOS can offer to save the password in iCloud Keychain.
                    .textContentType(.oneTimeCode)
                    .submitLabel(.go)
                    .focused($isFocused)
                    .onSubmit(send)
                    .accessibilityIdentifier("question.password")
                if canSave { Toggle("Save in Keychain", isOn: $saves) }
            } footer: {
                if isRetry {
                    Label("The server did not accept the last password.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                } else if canSave, saves {
                    Text("Face ID or your passcode protects it. It stays on this iPhone.")
                }
            }
        }
        .questionToolbar(title: "Connect", canSend: !password.isEmpty, send: send) { answer(nil) }
        .onAppear { isFocused = true }
    }

    private func send() {
        guard !password.isEmpty else { return }
        answer(.password(password, save: canSave && saves))
    }
}

/// Questions that the server wrote, for example for a one-time code.
struct ChallengeView: View {
    let host: Host
    let challenge: SSHChallenge
    let answer: @MainActor (SessionQuestion.Answer?) -> Void

    @State private var responses: [String]
    @FocusState private var focus: Int?

    init(
        host: Host, challenge: SSHChallenge, answer: @escaping @MainActor (SessionQuestion.Answer?) -> Void
    ) {
        self.host = host
        self.challenge = challenge
        self.answer = answer
        // `@State` is a macro since Xcode 27. This assignment must come after the other properties.
        responses = Array(repeating: "", count: challenge.prompts.count)
    }

    var body: some View {
        Form {
            Section {
                QuestionHeader(symbol: "ellipsis.rectangle", title: "The server asks", host: host)
            }
            .listRowBackground(Color.clear)
            if !challenge.instruction.isEmpty || !challenge.name.isEmpty {
                Section {
                    // The text is from the server, so it must not look like text of Tern.
                    if !challenge.name.isEmpty { Text(verbatim: challenge.name).font(.headline) }
                    if !challenge.instruction.isEmpty { Text(verbatim: challenge.instruction) }
                } header: {
                    Text("Message from the server")
                }
            }
            ForEach(Array(challenge.prompts.enumerated()), id: \.offset) { index, prompt in
                Section {
                    field(index, prompt)
                        .submitLabel(isLast(index) ? .go : .next)
                        .focused($focus, equals: index)
                        .onSubmit { if isLast(index) { send() } else { focus = index + 1 } }
                        .accessibilityIdentifier("question.answer.\(index)")
                } header: {
                    Text(verbatim: prompt.text).textCase(nil)
                }
            }
        }
        .questionToolbar(title: "Continue", canSend: true, send: send) { answer(nil) }
        .onAppear { focus = 0 }
    }

    @ViewBuilder private func field(_ index: Int, _ prompt: SSHChallenge.Prompt) -> some View {
        let isCode = ChallengeText.asksForCode(prompt.text)
        if prompt.isSecret {
            SecureField("Answer", text: $responses[index])
                .textContentType(.oneTimeCode)  // Never `.password`, see `PasswordQuestionView`.
        } else {
            TextField("Answer", text: $responses[index])
                .textContentType(isCode ? .oneTimeCode : nil)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private func isLast(_ index: Int) -> Bool { index == challenge.prompts.count - 1 }

    private func send() { answer(.responses(responses)) }
}

extension View {
    fileprivate func questionToolbar(
        title: LocalizedStringKey, canSend: Bool, send: @escaping () -> Void, cancel: @escaping () -> Void
    ) -> some View {
        toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel, action: cancel)
                    .accessibilityIdentifier("question.cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(title, action: send)
                    .disabled(!canSend)
                    .accessibilityIdentifier("question.send")
            }
        }
    }
}

import SwiftUI
import TernCard
import TernCore

/// A connection needs a signature from a security key.
struct HardwareKeyRequest {
    let key: KeyRecord
    let message: [UInt8]
    let reader: any HardwareKeyReading
}

/// Asks for the PIN and the key. The view stays open after an error, so that a wrong PIN does not end the connection.
struct HardwareKeyQuestionView: View {
    let host: Host
    let request: HardwareKeyRequest
    let answer: @MainActor (SessionQuestion.Answer?) -> Void

    @State private var pin = ""
    @State private var active: CardConnection?
    @State private var work: Task<Void, Never>?
    @State private var error: (any Error)?
    @FocusState private var isFocused: Bool

    private var hardware: HardwareKey? { request.key.hardware }
    private var asksForPIN: Bool { hardware?.asksForPINItself != true }
    private var isReady: Bool { !asksForPIN || pin.utf8.count >= OpenPGPCard.minimumPINLength }

    var body: some View {
        Form {
            Section {
                QuestionHeader(symbol: "key.radiowaves.forward", title: "Use your security key", host: host)
            }
            .listRowBackground(Color.clear)
            Section {
                LabeledContent("Key") { Text(verbatim: request.key.name) }
                if asksForPIN {
                    SecureField("PIN", text: $pin)
                        .textContentType(.oneTimeCode)  // Never `.password`, see `PasswordQuestionView`.
                        .focused($isFocused)
                        .disabled(active != nil)
                        .accessibilityIdentifier("question.pin")
                }
            } footer: {
                if asksForPIN {
                    Text("This is the user PIN of the OpenPGP application. Tern does not save it.")
                } else {
                    Text("Connect the device with a cable and open its OpenPGP app. Enter the PIN on the device.")
                }
            }
            HardwareKeySection(
                canUseNFC: request.reader.canUseNFC && hardware?.supportsNFC == true, isEnabled: isReady,
                active: active,
                cableHint: asksForPIN ? "Touch your key when it blinks." : "Continue on the screen of the device.",
                error: error, start: start)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { answer(nil) }
                    .accessibilityIdentifier("question.cancel")
            }
        }
        .onAppear { isFocused = asksForPIN }
        .onDisappear { work?.cancel() }
    }

    private func start(_ connection: CardConnection) {
        guard active == nil, isReady else { return }
        isFocused = false
        error = nil
        active = connection
        work = Task {
            defer { active = nil }
            do {
                let signature = try await request.reader.sign(
                    request.message, with: request.key, pin: asksForPIN ? pin : nil, over: connection)
                answer(.signature(signature))
            } catch {
                self.error = error
                // The next attempt must not use up another try with the same wrong PIN.
                if case CardError.wrongPIN = error { pin = "" }
            }
        }
    }
}

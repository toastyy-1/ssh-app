import SwiftUI
import TernCore

/// The settings that most people never change.
struct HostAdvancedView: View {
    @Binding var draft: HostDraft

    var body: some View {
        Form {
            Section {
                LabeledContent("Port") {
                    TextField("Port", text: $draft.port, prompt: Text(verbatim: "22"))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
            } footer: {
                if let problem = draft.portProblem { ProblemText(problem) }
            }

            Section {
                Toggle("Keep Session with tmux", isOn: $draft.usesTmux)
                if draft.usesTmux {
                    LabeledContent("Session Name") {
                        TextField("Session Name", text: $draft.tmuxSession, prompt: Text(verbatim: "tern"))
                            .keyboardType(.asciiCapable)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } footer: {
                if let problem = draft.tmuxProblem {
                    ProblemText(problem)
                } else {
                    Text("Your programs continue on the server when the connection drops. The server needs tmux.")
                }
            }

            Section {
                CodeField(text: $draft.startCommand, label: "Start command", placeholder: "cd /srv && ls")
            } header: {
                Text("Start Command")
            } footer: {
                Text("Tern runs this command after each connection.")
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
    }
}

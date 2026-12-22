import SwiftUI
import TernCore

/// Adds or changes a server. The first three fields are enough for most people. The rest has good default values.
struct HostEditor: View {
    private enum Field: Hashable { case address, username, name, password, group }

    @Environment(Vault.self) private var vault
    @Environment(\.credentials) private var credentials
    @Environment(\.dismiss) private var dismiss

    private let host: Host?
    @State private var draft = HostDraft()
    /// The draft at the start, to find out if the user changed something.
    @State private var initial = HostDraft()
    @State private var hasLoaded = false
    @State private var keyToInstall: KeyRecord?
    @State private var asksToDiscard = false
    @State private var error: (any Error)?
    @FocusState private var focus: Field?

    init(host: Host? = nil) {
        self.host = host
    }

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(host == nil ? "New Server" : "Edit Server")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(item: $keyToInstall) { key in
                    InstallKeyView(key: key, onDone: { dismiss() })
                        .navigationBarBackButtonHidden()
                }
        }
        .interactiveDismissDisabled(draft != initial)
        .errorAlert($error)
        .onAppear(perform: load)
        .onChange(of: vault.state) { _, state in
            // The editor stays open behind the lock screen, but a password must not stay in memory.
            if state != .unlocked { draft.password = "" }
        }
    }

    private var form: some View {
        Form {
            Section {
                addressField
                TextField("User", text: $draft.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .name }
                    .accessibilityIdentifier("editor.user")
                TextField("Name (optional)", text: $draft.name)
                    .textInputAutocapitalization(.words)
                    .focused($focus, equals: .name)
                    .submitLabel(.done)
                    .accessibilityIdentifier("editor.name")
            } footer: {
                addressFooter
            }

            HostSignInSection(draft: $draft)
            HostAppearanceSection(draft: $draft, groups: HostSection.groupNames(in: vault.contents.hosts))

            Section {
                NavigationLink {
                    HostAdvancedView(draft: $draft)
                } label: {
                    LabeledContent("Advanced") { Text(verbatim: advancedSummary) }
                }
            } footer: {
                if let problem = draft.portProblem ?? draft.tmuxProblem { ProblemText(problem) }
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: focus) { old, _ in
            if old == .address { draft.splitAddress() }
        }
    }

    private var addressField: some View {
        TextField("Address", text: $draft.address)
            .keyboardType(.URL)
            .focused($focus, equals: .address)
            .submitLabel(.next)
            .onSubmit {
                draft.splitAddress()
                focus = .username
            }
            .onChange(of: draft.address) { old, _ in draft.addressChanged(from: old) }
            .accessibilityIdentifier("editor.address")
    }

    @ViewBuilder private var addressFooter: some View {
        // While the user types, the address is often incomplete. Wait until they leave the field.
        if focus != .address, let problem = draft.addressProblem {
            ProblemText(problem)
        } else if let problem = draft.usernameProblem {
            ProblemText(problem)
        } else if host == nil {
            Text("For example server.example.com. You can also paste a complete ssh command.")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                if draft == initial { dismiss() } else { asksToDiscard = true }
            }
            .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save)
                .disabled(!draft.isValid)
                .accessibilityIdentifier("editor.save")
        }
    }

    private var advancedSummary: String {
        var parts: [String] = []
        if draft.port != String(Endpoint.defaultPort) { parts.append("Port \(draft.port)") }
        if draft.usesTmux { parts.append("tmux") }
        if !draft.startCommand.isEmpty { parts.append("Command") }
        return parts.joined(separator: ", ")
    }

    /// The vault comes from the environment, which is not available in `init`.
    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        draft = host.map { HostDraft($0) } ?? HostDraft(keys: vault.contents.keys)
        initial = draft
        if host == nil { focus = .address }
    }

    private func save() {
        do {
            draft.splitAddress()
            let saved = try HostStore(vault: vault, credentials: credentials).save(draft)
            // This also drops the password from the draft. It must not stay in memory longer than necessary.
            draft = HostDraft(saved)
            initial = draft
            // A new key does not work until the server knows it, so help with this step.
            if case .key(let id) = saved.authentication, saved.authentication != host?.authentication,
                let key = vault.contents.keys.first(where: { $0.id == id })
            {
                keyToInstall = key
            } else {
                dismiss()
            }
        } catch {
            self.error = error
        }
    }
}

/// The text below a field that is not valid.
struct ProblemText: View {
    private let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .foregroundStyle(.red)
    }
}

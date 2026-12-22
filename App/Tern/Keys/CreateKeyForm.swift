import SwiftUI
import TernCore
import TernKeys

struct CreateKeyForm: View {
    private enum Choice: CaseIterable, Identifiable {
        case secureEnclave, ed25519
        var id: Self { self }

        var title: String { self == .secureEnclave ? "Secure Enclave" : "Ed25519" }
        var symbol: String { self == .secureEnclave ? "lock.shield.fill" : "key.horizontal.fill" }
        var explanation: String {
            switch self {
            case .secureEnclave:
                "Recommended. A chip in this iPhone holds the key, so nobody can copy it. If you lose this iPhone, the key is lost too."
            case .ed25519:
                "For servers that accept only Ed25519. The Keychain of this iPhone holds the key, and Tern reads it to connect."
            }
        }
    }

    @Binding var method: NewKey.Method
    let onCreated: (KeyRecord) -> Void

    @Environment(Vault.self) private var vault
    @Environment(\.credentials) private var credentials
    @Environment(\.dismiss) private var dismiss
    @State private var choice = Choice.secureEnclave
    @State private var name = ""
    @State private var confirmsEachUse = false
    @State private var isWorking = false
    @State private var error: (any Error)?

    var body: some View {
        Form {
            KeyMethodSection(method: $method)
            Section("Type") {
                ForEach(Choice.allCases) { row(for: $0) }
            }
            KeyOptionsSection(name: $name, confirmsEachUse: $confirmsEachUse)
            Section {
                Button("Create Key") { Task { await create() } }
                    .disabled(isWorking || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if name.isEmpty { name = KeyUse.suggestedName(existing: vault.contents.keys.map(\.name)) }
        }
        .errorAlert($error)
    }

    private func row(for item: Choice) -> some View {
        Button {
            choice = item
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: item.symbol)
                    .foregroundStyle(item == .secureEnclave ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                    Text(item.explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(choice == item ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(choice == item ? .isSelected : [])
    }

    private func create() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            guard let credentials else { throw MessageError("The Keychain is not available.") }
            let name = name.trimmingCharacters(in: .whitespaces)
            let record =
                switch choice {
                case .secureEnclave:
                    try await credentials.createSecureEnclaveKey(name: name, confirmsEachUse: confirmsEachUse)
                case .ed25519:
                    try await credentials.add(.generateEd25519(), name: name, confirmsEachUse: confirmsEachUse)
                }
            onCreated(record)
            dismiss()
        } catch {
            self.error = error
        }
    }
}

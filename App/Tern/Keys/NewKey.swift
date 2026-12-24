import SwiftUI
import TernCore

/// Creates or imports a key, or adds a security key. The view closes itself when the key is ready.
struct NewKey: View {
    enum Method: String, CaseIterable, Identifiable {
        case create = "Create"
        case importing = "Import"
        case hardware = "Security Key"
        var id: Self { self }
    }

    private let onCreated: (KeyRecord) -> Void
    @State private var method = Method.create

    init(onCreated: @escaping (KeyRecord) -> Void = { _ in }) {
        self.onCreated = onCreated
    }

    var body: some View {
        // Each form is complete and has the picker at the top, because alerts must belong to a form and not to a section.
        Group {
            switch method {
            case .create: CreateKeyForm(method: $method, onCreated: onCreated)
            case .importing: ImportKeyForm(method: $method, onCreated: onCreated)
            case .hardware: HardwareKeyForm(method: $method, onCreated: onCreated)
            }
        }
        .navigationTitle("New Key")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct KeyMethodSection: View {
    @Binding var method: NewKey.Method

    var body: some View {
        Section {
            Picker("Method", selection: $method) {
                ForEach(NewKey.Method.allCases) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }
}

/// The name and the Face ID choice are the same for a new key and an imported key.
struct KeyOptionsSection: View {
    @Binding var name: String
    @Binding var confirmsEachUse: Bool

    var body: some View {
        Section {
            TextField("Name", text: $name)
                .autocorrectionDisabled()  // iOS can sync learned words through iCloud.
            Toggle("Ask for Face ID Each Time", isOn: $confirmsEachUse)
        } footer: {
            Text("If this is on, each connection needs Face ID or your passcode, even while Tern is unlocked.")
        }
    }
}

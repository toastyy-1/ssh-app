import SwiftUI
import TernSFTP

/// A small editor for configuration files.
struct RemoteTextEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: RemoteTextModel
    @State private var findRequests = 0
    @State private var asksToDiscard = false
    @State private var asksToReplace = false
    @State private var error: (any Error)?

    init(file: RemoteFile, browser: FileBrowserModel) {
        _model = State(initialValue: RemoteTextModel(file: file, browser: browser))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text(verbatim: model.file.shownName))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .interactiveDismissDisabled(model.isChanged || model.isSaving)
        // The view can appear a second time. It must not load again, because that would remove the changes.
        .task { if model.state == .loading { await model.load() } }
        .confirmationDialog(
            "This file changed on the server", isPresented: $asksToReplace, titleVisibility: .visible
        ) {
            Button("Replace with My Version", role: .destructive) { save(replacesOtherChanges: true) }
            Button("Load the New Version", role: .destructive) { Task { await model.load() } }
        } message: {
            Text("Somebody changed or deleted this file after you opened it. Only one version can stay.")
        }
        .errorAlert($error)
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading: ProgressView()
        case .failed(let message):
            LoadFailure(title: "Cannot Edit This File", message: message) { await model.load() }
        case .ready:
            CodeTextView(text: $model.text, label: "File content", findRequests: findRequests)
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") {
                if model.isChanged { asksToDiscard = true } else { dismiss() }
            }
            .disabled(model.isSaving)
            .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Find", systemImage: "magnifyingglass") { findRequests += 1 }
                .disabled(model.state != .ready)
        }
        ToolbarItem(placement: .confirmationAction) {
            if model.isSaving {
                ProgressView()
            } else {
                Button("Save") { save(replacesOtherChanges: false) }
                    .disabled(!model.isChanged)
            }
        }
    }

    private func save(replacesOtherChanges: Bool) {
        Task {
            do {
                if try await model.save(replacesOtherChanges: replacesOtherChanges) == .changedOnServer {
                    asksToReplace = true
                }
            } catch {
                if !ErrorText.isCancellation(error) { self.error = error }
            }
        }
    }
}

import SwiftUI
import TernCore

/// The files on a server. It has its own navigation stack, so show it in a sheet or as a full-screen cover.
struct FileBrowser: View {
    let host: Host

    @Environment(SessionManager.self) private var sessions
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var dismiss
    @State private var model: FileBrowserModel?

    init(host: Host) {
        self.host = host
    }

    var body: some View {
        content
            .task {
                guard model == nil else { return }
                let new = FileBrowserModel(host: host) { [sessions, host] in try await sessions.files(for: host) }
                model = new
                await new.start()
            }
            // A full-screen preview above the browser can also cause these two calls.
            .onAppear { model?.reopen() }
            .onDisappear { model?.close() }
            .onChange(of: vault.state) { _, state in
                if state != .unlocked { LocalFiles.removePreviews() }
            }
    }

    @ViewBuilder private var content: some View {
        if let model, case .loaded(let home) = model.state {
            FileStack(model: model, home: home)
        } else {
            NavigationStack {
                Group {
                    if let model, case .failed(let message) = model.state {
                        LoadFailure(title: "Cannot Open Files", message: message) { await model.start() }
                    } else {
                        ProgressView("Connecting…")
                    }
                }
                .navigationTitle(Text(verbatim: host.displayName))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
    }
}

private struct FileStack: View {
    @Bindable var model: FileBrowserModel
    let home: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // `/` is the root, so the back button leads to each parent folder.
        NavigationStack(path: $model.path) {
            folder(PathTrail.root)
                .navigationDestination(for: String.self) { folder($0) }
        }
    }

    private func folder(_ path: String) -> some View {
        FolderView(path: path, home: home, browser: model, onClose: { dismiss() })
    }
}

/// A full screen for an error, with a button to try again.
struct LoadFailure: View {
    let title: LocalizedStringKey
    let message: String
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(verbatim: message)
        } actions: {
            Button("Try Again") { Task { await retry() } }
                .buttonStyle(.bordered)
        }
    }
}

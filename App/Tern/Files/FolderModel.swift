import Foundation
import Observation
import TernSFTP

/// One folder on the server and the changes to it.
@Observable final class FolderModel {
    enum State: Equatable {
        case loading
        case loaded([RemoteFile])
        case failed(String)
    }

    let path: String
    private(set) var state = State.loading
    /// An error of an action. The list stays on the screen.
    var error: (any Error)?
    private let browser: FileBrowserModel

    init(path: String, browser: FileBrowserModel) {
        self.path = path
        self.browser = browser
    }

    var files: [RemoteFile] {
        if case .loaded(let files) = state { files } else { [] }
    }

    func load() async {
        do {
            state = .loaded(try await browser.withClient { [path] in try await $0.list(path) })
        } catch {
            // A screen that disappears cancels its own load.
            if ErrorText.isCancellation(error) { return }
            if case .loaded = state { self.error = error } else { state = .failed(ErrorText.message(for: error)) }
        }
    }

    func reload() async {
        if case .failed = state { state = .loading }
        await load()
    }

    func createFolder(named name: String) async {
        await change {
            try check(name)
            try await $0.createDirectory(RemotePath.join(path, name))
        }
    }

    func rename(_ file: RemoteFile, to name: String) async {
        guard name != file.name else { return }
        await change {
            try check(name)
            try await $0.rename(file.path, to: RemotePath.join(path, name))
        }
    }

    func setPermissions(_ bits: PermissionBits, of file: RemoteFile) async {
        await change { try await $0.setPermissions(bits.rawValue, at: file.path) }
    }

    /// Deletes one after the other and stops at the first error.
    func delete(_ files: [RemoteFile]) async {
        await change { client in
            for file in files { try await client.delete(file) }
        }
    }

    private func check(_ name: String) throws {
        if let problem = RemoteName.problem(name) { throw MessageError(problem) }
    }

    private func change(_ action: (SFTPClient) async throws -> Void) async {
        do {
            // The connection can close after the server did the work. A second run would then give a wrong error.
            try await browser.withClient(repeats: false, action)
        } catch {
            if !ErrorText.isCancellation(error) { self.error = error }
        }
        // Also after an error: some of the files can be gone.
        await load()
    }
}

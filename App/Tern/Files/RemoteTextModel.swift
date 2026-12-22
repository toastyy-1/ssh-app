import Foundation
import Observation
import TernSFTP

/// Loads a text file, and saves it only if nobody else changed it in the meantime.
@Observable final class RemoteTextModel {
    enum State: Equatable {
        case loading, ready
        case failed(String)
    }

    enum SaveResult { case saved, changedOnServer }

    static let maximumBytes = 1024 * 1024

    let file: RemoteFile
    private(set) var state = State.loading
    private(set) var isSaving = false
    var text = ""
    private(set) var savedText = ""

    @ObservationIgnored private let browser: FileBrowserModel
    @ObservationIgnored private var document: TextFile?
    @ObservationIgnored private var version: FileVersion?

    init(file: RemoteFile, browser: FileBrowserModel) {
        self.file = file
        self.browser = browser
    }

    private var path: String { file.path }

    var isChanged: Bool { state == .ready && text != savedText }

    static func canEdit(_ file: RemoteFile) -> Bool {
        guard file.kind == .file, (file.size ?? 0) <= UInt64(maximumBytes) else { return false }
        return [.text, .unknown].contains(PreviewKind(name: file.name))
    }

    func load() async {
        state = .loading
        do {
            // Read the version first. If the file changes during the download, the next save notices it.
            let version = try await currentVersion()
            let data = try await browser.withClient { [path] in try await $0.read(path, limit: Self.maximumBytes) }
            guard let document = TextFile(data) else {
                throw MessageError("This file is not UTF-8 text, so Tern cannot edit it without damage.")
            }
            self.version = version
            self.document = document
            text = document.text
            savedText = document.text
            state = .ready
        } catch {
            if !Task.isCancelled { state = .failed(ErrorText.message(for: error)) }
        }
    }

    /// Set `replacesOtherChanges` only after the user agreed.
    func save(replacesOtherChanges: Bool = false) async throws -> SaveResult {
        guard !isSaving, var document else { return .saved }
        isSaving = true
        defer { isSaving = false }

        if !replacesOtherChanges {
            do {
                if try await currentVersion() != version { return .changedOnServer }
            } catch SFTPError.notFound {
                // Somebody deleted the file. That is a change too.
                return .changedOnServer
            }
        }
        let newText = text
        document.text = newText
        try await browser.withClient { [path, data = document.data] in try await $0.write(data, to: path) }
        self.document = document
        savedText = newText
        version = try? await currentVersion()
        browser.folderChanged(RemotePath.parent(file.path))
        return .saved
    }

    private func currentVersion() async throws -> FileVersion {
        let info = try await browser.withClient { [path] in try await $0.info(path, followsLinks: true) }
        return FileVersion(size: info.size, modifiedAt: info.modifiedAt)
    }
}

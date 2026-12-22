import Foundation
import TernCore
import TernSFTP

/// Puts downloads and uploads of a file browser into the ``TransferCenter``.
extension FileBrowserModel {
    func download(_ files: [RemoteFile], center: TransferCenter = .shared) {
        for file in files {
            center.add(name: file.shownName, direction: .download) { [self] reporter in
                let folder = try LocalFiles.makeFolder(in: LocalFiles.transfers)
                defer { LocalFiles.remove(folder) }
                let name = RemotePath.safeLocalName(file.name)
                let partial = folder.appending(path: name, directoryHint: .notDirectory)
                try await withClient {
                    try await $0.download(file.path, to: partial) { reporter.update($0, $1) }
                }
                try Task.checkCancellation()
                // The file appears in Documents only when it is complete.
                return try LocalFiles.moveDownload(partial, named: name)
            }
        }
    }

    func upload(_ uploads: [Upload], to folder: String, center: TransferCenter = .shared) {
        for upload in uploads {
            center.add(
                name: UntrustedText.singleLine(upload.remoteName), direction: .upload
            ) { [self] reporter in
                let hasAccess = upload.source.startAccessingSecurityScopedResource()
                defer { if hasAccess { upload.source.stopAccessingSecurityScopedResource() } }
                let target = RemotePath.join(folder, upload.remoteName)
                try await withClient {
                    try await $0.upload(upload.source, to: target) { reporter.update($0, $1) }
                }
                upload.removeCopy()
                folderChanged(folder)
                return nil
            }
        }
    }
}

/// A local file that the user selected for an upload.
nonisolated struct Upload: Equatable, Sendable {
    let source: URL
    var remoteName: String
    /// True if `source` is a private copy, for example of a photo.
    let isCopy: Bool

    init(source: URL, isCopy: Bool = false) {
        self.source = source
        self.isCopy = isCopy
        remoteName = source.lastPathComponent
    }

    /// Each copy is alone in its own folder.
    func removeCopy() {
        if isCopy { LocalFiles.remove(source.deletingLastPathComponent()) }
    }

    /// Gives a free name to each upload that would replace a file, or a file of the same selection.
    static func keepingBoth(_ uploads: [Upload], existing: Set<String>) -> [Upload] {
        var taken = existing
        return uploads.map { upload in
            var upload = upload
            upload.remoteName = NameCollision.freeName(for: upload.remoteName) { taken.contains($0) }
            taken.insert(upload.remoteName)
            return upload
        }
    }
}

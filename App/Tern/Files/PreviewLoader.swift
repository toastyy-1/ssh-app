import Foundation
import Observation
import TernSFTP

/// Gets a temporary copy of a remote file for the quick preview.
@Observable final class PreviewLoader {
    struct Loading: Equatable {
        let name: String
        var fraction: Double?
    }

    /// Above this size the app asks first.
    static let freeLimit: UInt64 = 20 * 1024 * 1024

    private(set) var loading: Loading?
    /// The preview shows this file. SwiftUI sets it to nil when the user closes the preview.
    var url: URL? {
        didSet { if url == nil, oldValue != nil { removeCopy() } }
    }
    var error: (any Error)?

    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var stopDownload: (() -> Void)?
    @ObservationIgnored private var exceedsLimit = false

    func open(_ file: RemoteFile, browser: FileBrowserModel) {
        cancel()
        loading = Loading(name: file.shownName)
        task = Task {
            do {
                let copy = try await download(file, browser: browser)
                if Task.isCancelled { return }
                loading = nil
                url = copy
            } catch {
                // After a cancel, the state can already belong to the next file.
                if Task.isCancelled { return }
                loading = nil
                removeCopy()
                if !ErrorText.isCancellation(error) { self.error = error }
            }
        }
    }

    /// Stops the download. A preview that is already open stays open.
    func cancel() {
        task?.cancel()
        task = nil
        loading = nil
        if url == nil { removeCopy() }
    }

    private func removeCopy() {
        if let folder { LocalFiles.remove(folder) }
        folder = nil
    }

    private func download(_ file: RemoteFile, browser: FileBrowserModel) async throws -> URL {
        let folder = try LocalFiles.makeFolder(in: LocalFiles.previews)
        self.folder = folder
        let copy = folder.appending(path: RemotePath.safeLocalName(file.name), directoryHint: .notDirectory)
        // The size comes from the server and can be wrong. Stop if more data arrives than the user accepted.
        let limit = max(file.size ?? 0, Self.freeLimit)
        let work = Task {
            try await browser.withClient { [self] client in
                try await client.download(file.path, to: copy, progress: reporter(limit: limit).update)
            }
        }
        stopDownload = work.cancel
        defer { stopDownload = nil }
        do {
            try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
        } catch {
            if exceedsLimit { throw SFTPError.tooLarge }
            throw error
        }
        try LocalFiles.protect(copy)
        return try await PreviewCopy.prepare(copy, kind: PreviewKind(name: file.name))
    }

    private func reporter(limit: UInt64) -> ProgressReporter {
        exceedsLimit = false
        return ProgressReporter { [weak self] done, total in
            guard let self else { return }
            if done > limit {
                exceedsLimit = true
                stopDownload?()
            } else if let total, total > 0 {
                loading?.fraction = min(Double(done) / Double(total), 1)
            }
        }
    }
}

/// Makes a downloaded file ready for Quick Look.
nonisolated enum PreviewCopy {
    @concurrent static func prepare(_ file: URL, kind: PreviewKind) async throws -> URL {
        switch kind {
        case .image, .pdf: return file
        case .text, .unknown, .unsupported: break
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard TextFile.looksLikeText(data.prefix(8192)) else {
            throw MessageError("Tern cannot show this type of file. Download it to open it in another app.")
        }
        // The name ends with `.txt`, so that Quick Look shows the source text and does not run or render the file.
        let target = file.appendingPathExtension("txt")
        // The mark at the start tells Quick Look that the text is UTF-8.
        let mark = Data([0xEF, 0xBB, 0xBF])
        try (data.starts(with: mark) ? data : mark + data).write(
            to: target, options: [.atomic, .completeFileProtection])
        try LocalFiles.protect(target)
        return target
    }
}

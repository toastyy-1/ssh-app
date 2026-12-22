import CoreTransferable
import PhotosUI
import SwiftUI
import TernSFTP
import UniformTypeIdentifiers

enum UploadSource { case files, photos }

/// Selects files or photos and asks what to do if a name is in use on the server.
struct UploadPicker: ViewModifier {
    @Binding var source: UploadSource?
    let folder: FolderModel
    let browser: FileBrowserModel

    @State private var photos: [PhotosPickerItem] = []
    /// The uploads that wait for an answer about names in use.
    @State private var waiting: [Upload] = []
    @State private var conflicts: Set<String> = []
    @State private var asksAboutConflicts = false

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: isPresented(.files), allowedContentTypes: [.data], allowsMultipleSelection: true
            ) { result in
                do {
                    let uploads = try result.get().map { Upload(source: $0) }
                    Task { await prepare(uploads) }
                } catch {
                    if !ErrorText.isCancellation(error) { folder.error = error }
                }
            }
            .photosPicker(
                isPresented: isPresented(.photos), selection: $photos, maxSelectionCount: 50,
                matching: .any(of: [.images, .videos]), preferredItemEncoding: .current
            )
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                Task { await copy(items) }
            }
            .confirmationDialog(conflictTitle, isPresented: $asksAboutConflicts, titleVisibility: .visible) {
                Button("Keep Both") {
                    let existing = Set(folder.files.map(\.name))
                    browser.upload(Upload.keepingBoth(waiting, existing: existing), to: folder.path)
                }
                Button("Replace", role: .destructive) { browser.upload(waiting, to: folder.path) }
            } message: {
                Text("If you replace a file on the server, you cannot get the old one back.")
            }
    }

    private func isPresented(_ value: UploadSource) -> Binding<Bool> {
        Binding {
            source == value
        } set: {
            if !$0, source == value { source = nil }
        }
    }

    private var conflictTitle: String {
        conflicts.count == 1
            ? "“\(conflicts.first ?? "")” already exists on the server"
            : "\(conflicts.count) files already exist on the server"
    }

    private func prepare(_ uploads: [Upload]) async {
        guard !uploads.isEmpty else { return }
        // The list on the screen can be old, so ask the server for the names now.
        await folder.load()
        let existing = Set(folder.files.map(\.name))
        conflicts = existing.intersection(uploads.map(\.remoteName))
        if conflicts.isEmpty {
            browser.upload(uploads, to: folder.path)
        } else {
            waiting = uploads
            asksAboutConflicts = true
        }
    }

    private func copy(_ items: [PhotosPickerItem]) async {
        var uploads: [Upload] = []
        for item in items {
            do {
                guard let media = try await item.loadTransferable(type: PickedMedia.self) else { continue }
                uploads.append(Upload(source: media.file, isCopy: true))
            } catch {
                folder.error = MessageError("Tern could not read one of the photos.")
            }
        }
        await prepare(uploads)
    }
}

/// A photo or a video. The system deletes its file after the import, so this makes a private copy.
nonisolated struct PickedMedia: Transferable {
    let file: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { try PickedMedia(copyOf: $0.file) }
        FileRepresentation(importedContentType: .movie) { try PickedMedia(copyOf: $0.file) }
    }

    init(copyOf original: URL) throws {
        let folder = try LocalFiles.makeFolder(in: LocalFiles.transfers)
        file = folder.appending(path: original.lastPathComponent, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: original, to: file)
        try LocalFiles.protect(file)
    }
}

import SwiftUI
import TernSFTP

/// The questions of a folder screen. They are separate, so that the list stays easy to read.
struct FolderDialogs: ViewModifier {
    let folder: FolderModel
    let browser: FileBrowserModel
    @Binding var toDelete: [RemoteFile]
    @Binding var toRename: RemoteFile?
    @Binding var toPreview: RemoteFile?
    @Binding var toDownload: RemoteFile?
    @Binding var createsFolder: Bool
    @Binding var newName: String
    let onPreview: (RemoteFile) -> Void
    let onDeleted: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                DeleteText.title(for: toDelete), isPresented: asksToDelete, titleVisibility: .visible,
                presenting: toDelete
            ) { files in
                Button("Delete", role: .destructive) {
                    onDeleted()
                    Task { await folder.delete(files) }
                }
            } message: { files in
                Text(verbatim: DeleteText.message(for: files))
            }
            .confirmationDialog(
                "Preview “\(toPreview?.shownName ?? "")”?", isPresented: $toPreview.isPresent(),
                titleVisibility: .visible, presenting: toPreview
            ) { file in
                Button("Load Preview") { onPreview(file) }
                Button("Download Instead") { browser.download([file]) }
            } message: { file in
                Text(verbatim: "This file is large (\((file.size ?? 0).fileSizeText)).")
            }
            .confirmationDialog(
                "Download “\(toDownload?.shownName ?? "")”?", isPresented: $toDownload.isPresent(),
                titleVisibility: .visible, presenting: toDownload
            ) { file in
                Button("Download") { browser.download([file]) }
            } message: { _ in
                Text("Tern cannot show this type of file. After the download you can open it in another app.")
            }
            .alert("Rename", isPresented: $toRename.isPresent(), presenting: toRename) { file in
                nameField
                Button("Rename") { rename(file) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New Folder", isPresented: $createsFolder) {
                nameField
                Button("Create", action: createFolder)
                Button("Cancel", role: .cancel) {}
            }
    }

    private var nameField: some View {
        TextField("Name", text: $newName)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }

    private var asksToDelete: Binding<Bool> {
        Binding {
            !toDelete.isEmpty
        } set: {
            if !$0 { toDelete = [] }
        }
    }

    private func rename(_ file: RemoteFile) {
        let name = newName
        Task { await folder.rename(file, to: name) }
    }

    private func createFolder() {
        let name = newName
        Task { await folder.createFolder(named: name) }
    }
}

/// The words of the delete question. It always says if the content of a folder disappears too.
nonisolated enum DeleteText {
    static func title(for files: [RemoteFile]) -> String {
        files.count == 1 ? "Delete “\(files[0].shownName)”?" : "Delete \(files.count) Items?"
    }

    static func message(for files: [RemoteFile]) -> String {
        let folders = files.count { $0.kind == .directory }
        let end = "You cannot undo this."
        switch (folders, files.count) {
        case (0, _): return "The server deletes this immediately. " + end
        case (1, 1): return "This deletes the folder and everything in it. " + end
        case (1, _): return "One item is a folder. This also deletes everything in it. " + end
        default: return "\(folders) items are folders. This also deletes everything in them. " + end
        }
    }
}

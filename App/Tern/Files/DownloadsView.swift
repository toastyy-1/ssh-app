import SwiftUI

/// The files that the user downloaded. They are behind the app lock. The share sheet copies a file to another app.
struct DownloadsView: View {
    @State private var files: [Download] = []
    @State private var fileToDelete: Download?
    @State private var error: (any Error)?

    var body: some View {
        List {
            Section {
                ForEach(files) { file in
                    row(file)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { fileToDelete = file }
                        }
                }
            } footer: {
                if !files.isEmpty {
                    Text("These files are only in Tern. To use a file in another app, share it.")
                }
            }
        }
        .overlay {
            if files.isEmpty {
                EmptyState("No Downloads", symbol: "arrow.down.circle", message: "Files from your servers appear here.")
            }
        }
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete This File?", isPresented: $fileToDelete.isPresent(), titleVisibility: .visible,
            presenting: fileToDelete
        ) { file in
            Button("Delete \(file.name)", role: .destructive) { delete(file) }
        } message: { _ in
            Text("The file on the server stays.")
        }
        .errorAlert($error)
        .onAppear { files = Download.all() }
    }

    private func row(_ file: Download) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: file.name).lineLimit(1).truncationMode(.middle)
                Text(verbatim: "\(file.size.fileSizeText), \(file.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ShareLink(item: file.url) { Label("Share", systemImage: "square.and.arrow.up") }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }

    private func delete(_ file: Download) {
        do {
            try FileManager.default.removeItem(at: file.url)
        } catch {
            self.error = error
        }
        files = Download.all()
    }
}

struct Download: Identifiable {
    let url: URL
    let size: UInt64
    let date: Date
    var id: URL { url }
    var name: String { url.lastPathComponent }

    /// The newest is first.
    static func all(in folder: URL = LocalFiles.downloads) -> [Download] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return (items ?? []).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return Download(
                url: url, size: UInt64(max(values.fileSize ?? 0, 0)),
                date: values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }
}

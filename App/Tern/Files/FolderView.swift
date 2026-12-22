import QuickLook
import SwiftUI
import TernCore
import TernSFTP

/// One folder: the list, the search and the actions.
struct FolderView: View {
    /// A task that opens above the list.
    private enum Sheet: Identifiable {
        case edit(RemoteFile)
        case permissions(RemoteFile)
        case transfers

        var id: String {
            switch self {
            case .edit(let file): "edit" + file.path
            case .permissions(let file): "permissions" + file.path
            case .transfers: "transfers"
            }
        }
    }

    let path: String
    let home: String
    let onClose: @MainActor () -> Void
    @Bindable private var browser: FileBrowserModel
    private let transfers = TransferCenter.shared

    @State private var folder: FolderModel
    @State private var preview = PreviewLoader()
    @State private var query = ""
    @State private var editMode = EditMode.inactive
    @State private var selection: Set<RemoteFile.ID> = []
    @State private var sheet: Sheet?
    @State private var toDelete: [RemoteFile] = []
    @State private var toRename: RemoteFile?
    @State private var toPreview: RemoteFile?
    @State private var toDownload: RemoteFile?
    @State private var createsFolder = false
    @State private var newName = ""
    @State private var uploadSource: UploadSource?

    init(path: String, home: String, browser: FileBrowserModel, onClose: @escaping @MainActor () -> Void) {
        self.path = path
        self.home = home
        self.browser = browser
        self.onClose = onClose
        _folder = State(initialValue: FolderModel(path: path, browser: browser))
    }

    private var isSelecting: Bool { editMode.isEditing }
    private var files: [RemoteFile] { browser.order.apply(to: folder.files, matching: query) }
    private var selectedFiles: [RemoteFile] { files.filter { selection.contains($0.id) } }

    var body: some View {
        list
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu { FolderPathMenu(path: path, home: home, browser: browser) }
            .toolbar { toolbar }
            .task(id: browser.revisions[path]) { await folder.load() }
            .safeAreaInset(edge: .bottom) {
                if let loading = preview.loading { PreviewLoadingBar(loading: loading, onCancel: preview.cancel) }
            }
            .quickLookPreview($preview.url)
            .onDisappear(perform: preview.cancel)
            .modifier(dialogs)
            .modifier(UploadPicker(source: $uploadSource, folder: folder, browser: browser))
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .edit(let file): RemoteTextEditor(file: file, browser: browser)
                case .permissions(let file):
                    PermissionsEditor(file: file) { bits in Task { await folder.setPermissions(bits, of: file) } }
                case .transfers: TransferList(center: transfers)
                }
            }
            .errorAlert($folder.error)
            .errorAlert($preview.error)
    }

    // MARK: List

    private var list: some View {
        List(selection: $selection) {
            ForEach(files) { file in
                row(file)
                    .contextMenu { if !isSelecting { menu(for: file) } }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        // Not a `destructive` role: the row must stay until the user confirms.
                        Button("Delete", systemImage: "trash") { toDelete = [file] }
                            .tint(.red)
                        if file.kind == .file {
                            Button("Download", systemImage: "arrow.down.circle") { browser.download([file]) }
                                .tint(.blue)
                        }
                    }
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .overlay { emptyOverlay }
        .searchable(
            text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search this folder"
        )
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .refreshable { await folder.reload() }
    }

    @ViewBuilder private func row(_ file: RemoteFile) -> some View {
        if isSelecting {
            // While the user selects, a tap must select the row and not open the item.
            FileRow(file: file)
        } else if file.kind == .directory {
            NavigationLink(value: file.path) { FileRow(file: file) }
        } else {
            Button {
                open(file)
            } label: {
                FileRow(file: file)
            }
        }
    }

    @ViewBuilder private var emptyOverlay: some View {
        switch folder.state {
        case .loading: ProgressView()
        case .failed(let message):
            LoadFailure(title: "Cannot Open This Folder", message: message) { await folder.reload() }
        case .loaded(let all):
            if files.isEmpty {
                if !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if all.isEmpty {
                    EmptyState("Empty Folder", symbol: "folder", message: "Upload a file or create a folder.")
                } else {
                    EmptyState(
                        "Only Hidden Items", symbol: "eye.slash", message: "All items in this folder are hidden."
                    ) {
                        Button("Show Hidden Items") { browser.order.showsHidden = true }
                    }
                }
            }
        }
    }

    @ViewBuilder private func menu(for file: RemoteFile) -> some View {
        Section {
            if file.kind == .file {
                Button("Quick Look", systemImage: "eye") { open(file) }
                if RemoteTextModel.canEdit(file) {
                    Button("Edit", systemImage: "square.and.pencil") { sheet = .edit(file) }
                }
                Button("Download", systemImage: "arrow.down.circle") { browser.download([file]) }
            }
        }
        Section {
            Button("Rename", systemImage: "pencil") {
                newName = file.name
                toRename = file
            }
            Button("Copy Path", systemImage: "doc.on.doc") { LocalPasteboard.copy(file.path) }
            if file.permissions != nil, file.kind != .link {
                Button("Permissions", systemImage: "lock") { sheet = .permissions(file) }
            }
        }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { toDelete = [file] }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: endSelection) }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Download", systemImage: "arrow.down.circle") {
                    browser.download(selectedFiles)
                    endSelection()
                    sheet = .transfers
                }
                // The app downloads files. It does not download folders.
                .disabled(selectedFiles.isEmpty || selectedFiles.contains { $0.kind != .file })
                Spacer()
                Text(verbatim: "\(selectedFiles.count) selected")
                    .font(.footnote)
                Spacer()
                Button("Delete", systemImage: "trash") { toDelete = selectedFiles }
                    .disabled(selectedFiles.isEmpty)
            }
        } else {
            if !transfers.transfers.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(
                        transfers.active.isEmpty ? "Transfers" : "\(transfers.active.count) Active Transfers",
                        systemImage: transfers.active.isEmpty
                            ? "arrow.up.arrow.down" : "arrow.up.arrow.down.circle.fill"
                    ) {
                        sheet = .transfers
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close", systemImage: "xmark", action: onClose)
            }
        }
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Section {
                Button("Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } }
                    .disabled(files.isEmpty)
                Button("New Folder", systemImage: "folder.badge.plus") {
                    newName = ""
                    createsFolder = true
                }
                Menu("Upload", systemImage: "square.and.arrow.up") {
                    Button("Files", systemImage: "folder") { uploadSource = .files }
                    Button("Photos", systemImage: "photo.on.rectangle") { uploadSource = .photos }
                }
            }
            Picker("Sort By", selection: $browser.order.field) {
                ForEach(FileOrder.Field.allCases) { Text($0.title) }
            }
            Section {
                Toggle("Reverse Order", isOn: $browser.order.isReversed)
                Toggle("Show Hidden Items", isOn: $browser.order.showsHidden)
            }
        }
    }

    // MARK: Actions

    private var title: String {
        path == PathTrail.root ? browser.host.displayName : UntrustedText.singleLine(RemotePath.lastComponent(path))
    }

    private var dialogs: FolderDialogs {
        FolderDialogs(
            folder: folder, browser: browser, toDelete: $toDelete, toRename: $toRename, toPreview: $toPreview,
            toDownload: $toDownload, createsFolder: $createsFolder, newName: $newName,
            onPreview: { preview.open($0, browser: browser) }, onDeleted: endSelection
        )
    }

    private func endSelection() {
        withAnimation { editMode = .inactive }
        selection = []
    }

    private func open(_ file: RemoteFile) {
        switch file.kind {
        case .directory: browser.path.append(file.path)
        case .link: Task { await openLink(file) }
        case .file:
            if PreviewKind(name: file.name) == .unsupported {
                toDownload = file
            } else if (file.size ?? 0) > PreviewLoader.freeLimit {
                toPreview = file
            } else {
                preview.open(file, browser: browser)
            }
        // A device or a socket has no content that ends.
        case .other: folder.error = MessageError("This is a special file of the system. Tern cannot open it.")
        }
    }

    private func openLink(_ link: RemoteFile) async {
        do {
            var target = try await browser.withClient { try await $0.info(link.path, followsLinks: true) }
            // Keep the path and the name that the user sees.
            target.path = link.path
            target.name = link.name
            if target.kind == .link { throw SFTPError.notFound }
            open(target)
        } catch {
            if !ErrorText.isCancellation(error) { folder.error = error }
        }
    }
}

/// The parent folders, as in the title menu of the Files app.
private struct FolderPathMenu: View {
    let path: String
    let home: String
    let browser: FileBrowserModel

    var body: some View {
        Section {
            ForEach(PathTrail.parents(of: path), id: \.self) { parent in
                Button {
                    browser.open(parent)
                } label: {
                    Label {
                        Text(
                            verbatim: parent == PathTrail.root
                                ? "/" : UntrustedText.singleLine(RemotePath.lastComponent(parent)))
                    } icon: {
                        Image(systemName: parent == PathTrail.root ? "server.rack" : "folder")
                    }
                }
            }
        }
        Section {
            if path != home { Button("Home", systemImage: "house") { browser.open(home) } }
            Button("Copy Path", systemImage: "doc.on.doc") { LocalPasteboard.copy(path) }
        }
    }
}

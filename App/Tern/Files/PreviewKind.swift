import Foundation
import TernSFTP
import UniformTypeIdentifiers

/// Decides from the name of a file how the app shows it.
nonisolated enum PreviewKind: Equatable, Sendable {
    case image, pdf, text
    /// The name says nothing, for example `Makefile` or `app.log.1`. Look at the content.
    case unknown
    /// For example an archive or a video.
    case unsupported

    /// iOS connects some of these with other types: `.ts` is a video and `.key` is a Keynote document. On a server they
    /// are almost always text.
    private static let textEndings: Set<String> = [
        "cfg", "conf", "env", "go", "ini", "jsx", "key", "lock", "log", "mod", "mts", "pub", "rs", "service", "timer",
        "toml", "ts", "tsx", "vue", "yaml", "yml",
    ]

    init(name: String) {
        let ending = (name as NSString).pathExtension.lowercased()
        if Self.textEndings.contains(ending) {
            self = .text
            return
        }
        guard !ending.isEmpty, let type = UTType(filenameExtension: ending), !type.isDynamic else {
            self = .unknown
            return
        }
        // SVG and HTML files can load content from the internet. That would show the address of this phone to other
        // servers, so the app shows only their source text.
        if type.conforms(to: .svg) || type.conforms(to: .text) || type.conforms(to: .propertyList) {
            self = .text
        } else if type.conforms(to: .pdf) {
            self = .pdf
        } else if type.conforms(to: .image) {
            self = .image
        } else if type.conforms(to: .archive) || type.conforms(to: .audiovisualContent)
            || type.conforms(to: .executable)
        {
            self = .unsupported
        } else {
            self = .unknown
        }
    }
}

nonisolated extension RemoteFile {
    var symbol: String {
        switch kind {
        case .directory: return "folder.fill"
        case .link: return "arrow.up.right.square"
        case .other: return "gearshape"
        case .file: break
        }
        switch PreviewKind(name: name) {
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .text: return "doc.text"
        case .unknown: return "doc"
        case .unsupported:
            let type = UTType(filenameExtension: (name as NSString).pathExtension.lowercased())
            if type?.conforms(to: .archive) == true { return "doc.zipper" }
            if type?.conforms(to: .audiovisualContent) == true { return "play.rectangle" }
            return "doc"
        }
    }
}

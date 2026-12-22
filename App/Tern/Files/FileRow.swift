import SwiftUI
import TernCore
import TernSFTP

struct FileRow: View {
    let file: RemoteFile

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: file.symbol)
                .font(.title2)
                .foregroundStyle(file.kind == .directory ? Color.accentColor : Color.secondary)
                .frame(minWidth: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: file.shownName)
                    .lineLimit(2)
                    .truncationMode(.middle)
                if !details.isEmpty {
                    Text(verbatim: details)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.primary)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: kindHint))
    }

    private var details: String {
        var parts: [String] = []
        if let date = file.modifiedAt { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        if file.kind == .file, let size = file.size { parts.append(size.fileSizeText) }
        return parts.joined(separator: " · ")
    }

    private var kindHint: String {
        switch file.kind {
        case .directory: "Folder"
        case .link: "Link"
        case .file, .other: ""
        }
    }
}

nonisolated extension RemoteFile {
    /// The server controls the name, so the app never shows it without cleaning.
    var shownName: String {
        let clean = UntrustedText.singleLine(name)
        return clean.isEmpty ? "(no visible name)" : clean
    }
}

nonisolated extension UInt64 {
    /// `2.4 MB`
    var fileSizeText: String { Int64(clamping: self).formatted(.byteCount(style: .file)) }
}

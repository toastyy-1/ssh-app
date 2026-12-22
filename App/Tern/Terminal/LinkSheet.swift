import SwiftUI

/// Asks before it opens a link from the terminal. The server chose the link.
struct LinkSheet: View {
    let request: LinkRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("This link goes to").font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: request.host).font(.title2.weight(.semibold))
                    }
                    Text(verbatim: request.url.absoluteString)
                        .font(.footnote.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                    if !request.isEncrypted {
                        Label("The connection to this website is not encrypted.", systemImage: "lock.open")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Text("The link comes from the server. The visible text can be different from the address.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .navigationTitle("Open Link?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Copy", systemImage: "doc.on.doc") {
                        LocalPasteboard.copy(request.url.absoluteString)
                        dismiss()
                    }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button("Open", systemImage: "safari") {
                        openURL(request.url)
                        dismiss()
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.glassProminent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

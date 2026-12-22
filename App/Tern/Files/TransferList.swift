import SwiftUI

/// All downloads and uploads since the start of the app.
struct TransferList: View {
    let center: TransferCenter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(center.transfers) { transfer in
                        TransferRow(transfer: transfer, center: center)
                            .swipeActions {
                                Button("Remove", systemImage: "trash", role: .destructive) { center.remove(transfer) }
                            }
                    }
                } footer: {
                    if !center.active.isEmpty {
                        Text("Keep Tern open until the transfers are complete.")
                    } else if !center.transfers.isEmpty {
                        Text("Downloads are in the Files app, under On My iPhone > Tern.")
                    }
                }
            }
            .overlay {
                if center.transfers.isEmpty {
                    EmptyState(
                        "No Transfers", symbol: "arrow.up.arrow.down",
                        message: "Your downloads and uploads appear here."
                    )
                }
            }
            .navigationTitle("Transfers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { center.removeFinished() }
                        .disabled(center.transfers.count == center.active.count)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TransferRow: View {
    let transfer: Transfer
    let center: TransferCenter

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.direction == .download ? "arrow.down.circle" : "arrow.up.circle")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityLabel(transfer.direction == .download ? "Download" : "Upload")
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: transfer.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if transfer.state == .running {
                    // Without a fraction, the bar shows that the end is not known.
                    ProgressView(value: transfer.fraction)
                }
                Text(verbatim: status)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            action
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var action: some View {
        switch transfer.state {
        case .waiting, .running:
            Button("Cancel", systemImage: "xmark.circle.fill") { center.cancel(transfer) }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
        case .finished(let file?):
            ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }
                .labelStyle(.iconOnly)
        case .finished(nil):
            Image(systemName: "checkmark").foregroundStyle(.green).accessibilityHidden(true)
        case .failed, .cancelled:
            Button("Try Again", systemImage: "arrow.clockwise") { center.retry(transfer) }
                .labelStyle(.iconOnly)
        }
    }

    private var status: String {
        switch transfer.state {
        case .waiting: return "Waiting"
        case .running:
            let done = transfer.completedBytes.fileSizeText
            return transfer.totalBytes.map { "\(done) of \($0.fileSizeText)" } ?? done
        case .finished: return transfer.direction == .download ? "Downloaded" : "Uploaded"
        case .failed(let message): return message
        case .cancelled: return "Cancelled"
        }
    }
}

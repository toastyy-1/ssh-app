import SwiftUI

/// Settings > Updates
struct UpdateSettingsView: View {
    @Environment(UpdateChecker.self) private var updates
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            if let update = updates.availableUpdate {
                UpdateSection(update: update)
            }
            Section {
                LabeledContent("Installed version", value: "\(updates.installedVersion) (\(updates.installedBuild))")
                Button {
                    Task { await updates.check() }
                } label: {
                    HStack {
                        Text("Check for Updates")
                        Spacer()
                        if updates.state == .checking { ProgressView() }
                    }
                }
                .disabled(updates.state == .checking)
            } footer: {
                switch updates.state {
                case .upToDate: Text("Tern is up to date.")
                case .failed(let reason): Text(reason)
                case .idle, .checking, .available: EmptyView()
                }
            }
            Section {
                Toggle("Check Automatically", isOn: $preferences.checksForUpdates)
            } footer: {
                Text(
                    "Once a day, Tern reads one small file from GitHub Pages. This is a normal web request: GitHub sees your IP address, but Tern sends nothing about you, your iPhone or your servers. Tern never installs an update by itself."
                )
            }
            Section {
                Link(destination: UpdateChannel.page) {
                    Label("Open the Install Page", systemImage: "safari")
                }
            }
        }
        .navigationTitle("Updates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct UpdateSection: View {
    @Environment(UpdateChecker.self) private var updates
    let update: UpdateInfo

    private var isSupported: Bool { update.runs(on: ProcessInfo.processInfo.operatingSystemVersion) }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tern \(update.version)").font(.title2.bold())
                    Text("Build \(String(update.build))").font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if !update.notes.isEmpty {
                    // `verbatim`: the text comes from the network and must not become Markdown with links.
                    Text(verbatim: update.notes).font(.callout)
                }
                Button {
                    Task { await updates.install() }
                } label: {
                    Text("Install Update").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(!isSupported)
            }
            .padding(.vertical, 6)
        } footer: {
            Text(explanation)
        }
    }

    private var explanation: String {
        if !isSupported { return "This version needs iOS \(update.minimumOS). Update iOS first." }
        return switch updates.installation {
        case .notStarted:
            "iOS asks you to confirm. Tern then closes to install the update, and open sessions end. Your servers, keys and settings stay."
        case .requested:
            "Confirm the installation, then go to the Home Screen. If the icon of Tern stays at “Waiting…”, close Tern in the app switcher."
        case .impossible:
            "iOS did not accept the install link. Open the install page below in Safari and tap Install there."
        }
    }
}

/// A small mark for the Updates row in Settings. It takes no space if there is no update.
struct UpdateBadge: View {
    @Environment(UpdateChecker.self) private var updates

    var body: some View {
        if updates.availableUpdate != nil {
            Text("1")
                .font(.footnote.bold())
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.red, in: .capsule)
                .accessibilityLabel("Update available")
        }
    }
}

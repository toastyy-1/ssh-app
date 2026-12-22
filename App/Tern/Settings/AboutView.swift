import SwiftUI

struct AboutView: View {
    private static let source = URL(string: "https://github.com/toastyy-1/ssh-app")

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    BirdMark(size: 72)
                    Text(verbatim: "Tern").font(.title2.bold())
                    Text(verbatim: version)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .listRowBackground(Color.clear)
            }
            Section {
                Label("All data stays on this iPhone.", systemImage: "iphone")
                Label("No account, no tracking, no cloud.", systemImage: "hand.raised")
            } header: {
                Text("Privacy")
            } footer: {
                Text("Tern talks only to your servers, and to the update page if you permit it.")
            }
            Section {
                NavigationLink("Open Source Licences") { LicenceList() }
                if let source = Self.source { Link("Source Code", destination: source) }
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let number = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(number) (\(build))"
    }
}

private struct LicenceList: View {
    var body: some View {
        Form {
            ForEach(Licence.all) { licence in
                Section {
                    LabeledContent(licence.name, value: licence.kind)
                    if let url = URL(string: licence.address) { Link("Website", destination: url) }
                } footer: {
                    Text(verbatim: licence.notice)
                }
            }
        }
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}

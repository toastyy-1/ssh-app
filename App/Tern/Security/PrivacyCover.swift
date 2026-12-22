import SwiftUI

/// Hides the content when the app is not active. It shows only the app name.
///
/// The background is opaque and not a material: large terminal text can still be readable through a blur.
struct PrivacyCover: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bird.fill")
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(.tint)
            Text(verbatim: "Tern")
                .font(.title2.weight(.semibold))
        }
        .fillsScreen()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tern. The content is hidden.")
        .accessibilityIdentifier("privacy-cover")
    }
}

extension View {
    /// An opaque full screen. With very large text the content scrolls, so that all buttons stay reachable.
    func fillsScreen() -> some View {
        ViewThatFits(in: .vertical) {
            self
            ScrollView { self }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .all)
    }
}

#Preview { PrivacyCover() }

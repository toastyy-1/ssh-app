import SwiftUI

/// The first start: three short points and one button.
struct WelcomeView: View {
    /// Creates the vault. The button is not available while this runs.
    let onContinue: () async -> Void
    @State private var isWorking = false

    init(onContinue: @escaping () async -> Void) {
        self.onContinue = onContinue
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 20) {
                    BirdMark(size: 96)
                    Text("Welcome to Tern")
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: 28) {
                    WelcomePoint(
                        symbol: "lock.shield", title: "Keys Stay in the Secure Enclave",
                        text: "New keys live in a chip in your iPhone. Nobody can copy them."
                    )
                    WelcomePoint(
                        symbol: "iphone", title: "Everything Stays on This iPhone",
                        text: "No account, no cloud and no tracking."
                    )
                    WelcomePoint(
                        symbol: "arrow.uturn.forward", title: "Pick Up Where You Left Off",
                        text: "Tern connects again and opens your session as you left it."
                    )
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 72)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(action: start) {
                Text("Get Started")
                    .font(.headline)
                    .frame(maxWidth: 440)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(isWorking)
            .accessibilityIdentifier("welcome.start")
            .padding(.horizontal, 32)
            .padding(.vertical, 12)
        }
    }

    private func start() {
        guard !isWorking else { return }
        isWorking = true
        Task {
            await onContinue()
            isWorking = false
        }
    }
}

private struct WelcomePoint: View {
    let symbol: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tint)
                .frame(minWidth: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

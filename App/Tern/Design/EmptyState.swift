import SwiftUI

/// The screen for "nothing here yet": a symbol, one sentence and at most a few actions.
struct EmptyState<Actions: View>: View {
    private let title: LocalizedStringKey
    private let symbol: String
    private let message: LocalizedStringKey
    private let actions: Actions

    init(
        _ title: LocalizedStringKey, symbol: String, message: LocalizedStringKey,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.symbol = symbol
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            actions
        }
    }
}

extension EmptyState where Actions == EmptyView {
    init(_ title: LocalizedStringKey, symbol: String, message: LocalizedStringKey) {
        self.init(title, symbol: symbol, message: message) { EmptyView() }
    }
}

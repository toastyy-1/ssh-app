import SwiftUI

extension View {
    /// Shows an alert while `error` has a value. An action that the user cancelled shows nothing.
    func errorAlert(_ error: Binding<(any Error)?>) -> some View {
        modifier(ErrorAlert(error: error))
    }
}

private struct ErrorAlert: ViewModifier {
    @Binding var error: (any Error)?

    private var isPresented: Binding<Bool> {
        Binding {
            error.map { !ErrorText.isCancellation($0) } ?? false
        } set: { isPresented in
            if !isPresented { error = nil }
        }
    }

    func body(content: Content) -> some View {
        content.alert("Something Went Wrong", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: error.map(ErrorText.message(for:)) ?? "")
        }
    }
}

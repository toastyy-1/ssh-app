import SwiftUI
import UIKit

extension View {
    /// Shows the questions of all connections. Add this one time, to the root view.
    ///
    /// The questions have their own window. A question can come while the terminal, a file browser or another sheet is
    /// on the screen, and a normal sheet cannot appear above those.
    func sessionQuestions() -> some View {
        modifier(SessionQuestions())
    }
}

private struct SessionQuestions: ViewModifier {
    @Environment(SessionManager.self) private var sessions
    @Environment(Preferences.self) private var preferences
    @State private var presenter = QuestionPresenter()

    func body(content: Content) -> some View {
        content.onChange(of: sessions.question?.id, initial: true) {
            presenter.show(sessions.question, preferences: preferences) { sessions.question = nil }
        }
    }
}

/// Shows one question in a window above the app. The cover of the app lock is above this window.
final class QuestionPresenter: NSObject, UIAdaptivePresentationControllerDelegate {
    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var cancel: () -> Void = {}

    func show(_ question: SessionQuestion?, preferences: Preferences, cancel: @escaping () -> Void) {
        guard let question else { return hide() }
        guard let scene = currentScene() else { return }
        self.cancel = cancel

        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.windowLevel = .normal + 1
        window.rootViewController = root
        let old = self.window
        // After one question the next can follow at once. The window to return to is still the window of the app.
        if old == nil { previousKeyWindow = scene.windows.first { $0.isKeyWindow } }
        // The theme of the terminal or the settings can use a different style than the system.
        window.overrideUserInterfaceStyle = topStyle(in: previousKeyWindow)
        window.makeKeyAndVisible()
        self.window = window
        old?.isHidden = true
        old?.rootViewController = nil

        let sheet = UIHostingController(
            rootView: SessionQuestionSheet(question: question).environment(preferences))
        sheet.modalPresentationStyle = .pageSheet
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        // A fingerprint must be visible as a whole. A password needs little space.
        if question.needsFullHeight { sheet.sheetPresentationController?.selectedDetentIdentifier = .large }
        sheet.presentationController?.delegate = self
        root.present(sheet, animated: true)
    }

    /// The user swiped the sheet down.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        close(window)
        cancel()
    }

    private func hide() {
        guard let window else { return }
        guard let root = window.rootViewController, root.presentedViewController != nil else { return close(window) }
        root.dismiss(animated: true) { [weak self] in self?.close(window) }
    }

    private func close(_ closed: UIWindow?) {
        guard let closed else { return }
        let wasKey = closed.isKeyWindow
        closed.isHidden = true
        closed.rootViewController = nil
        if wasKey { previousKeyWindow?.makeKey() }
        if window === closed { window = nil }
    }

    private func topStyle(in window: UIWindow?) -> UIUserInterfaceStyle {
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top?.traitCollection.userInterfaceStyle ?? .unspecified
    }

    private func currentScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

extension SessionQuestion {
    fileprivate var needsFullHeight: Bool {
        switch kind {
        case .trustNewHost, .hostKeyChanged, .hardwareKey: true
        case .password, .challenge: false
        }
    }
}

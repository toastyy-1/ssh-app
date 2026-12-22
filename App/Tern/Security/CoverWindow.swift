import SwiftUI
import UIKit

/// A window above all other windows of the app.
///
/// An overlay in the root view does not cover sheets and full-screen covers, and the terminal is a full-screen cover.
/// Sessions stay alive behind this window.
final class CoverWindow {
    private var window: UIWindow?
    /// What had the keyboard focus before. The focus returns there, so that the user can continue to type.
    private weak var coveredKeyWindow: UIWindow?
    private weak var coveredResponder: UIResponder?

    init() {
        // If a covered view takes the keyboard focus, its window becomes the key window. Then typed text could go to a
        // server while the app is locked. Take the focus back.
        NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepKeyboardFocus() }
        }
    }

    /// Works without animation and before it returns: iOS takes the picture for the app switcher directly after this.
    func show(_ cover: AppLock.Cover, lock: AppLock) {
        guard cover != .none else { return hide() }
        guard let scene = currentScene() else { return }

        let content = CoverContent(cover: cover, lock: lock)
        let window: UIWindow
        if let existing = self.window, existing.windowScene === scene,
            let host = existing.rootViewController as? UIHostingController<CoverContent>
        {
            window = existing
            host.rootView = content
        } else {
            self.window?.isHidden = true
            window = makeWindow(scene, content)
            self.window = window
        }

        UIView.performWithoutAnimation {
            if window.isHidden {
                let keyWindow = scene.windows.first { $0.isKeyWindow }
                coveredKeyWindow = keyWindow
                coveredResponder = keyWindow?.focusedView
                // The app can have its own light or dark setting, which this window does not get by itself.
                if let style = keyWindow?.rootViewController?.traitCollection.userInterfaceStyle {
                    window.overrideUserInterfaceStyle = style
                }
                window.isHidden = false
            }
            for other in scene.windows where other !== window {
                other.endEditing(true)
                other.accessibilityElementsHidden = true
            }
            window.makeKey()
            window.layoutIfNeeded()
        }
    }

    private func hide() {
        guard let window, !window.isHidden else { return }
        window.isHidden = true
        for other in window.windowScene?.windows ?? [] where other !== window {
            other.accessibilityElementsHidden = false
        }
        coveredKeyWindow?.makeKey()
        if let view = coveredResponder as? UIView, view.window != nil { view.becomeFirstResponder() }
        coveredResponder = nil
    }

    private func keepKeyboardFocus() {
        guard let window, !window.isHidden, !window.isKeyWindow else { return }
        for other in window.windowScene?.windows ?? [] where other !== window { other.endEditing(true) }
        window.makeKey()
    }

    private func currentScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
            ?? scenes.first
    }

    private func makeWindow(_ scene: UIWindowScene, _ content: CoverContent) -> UIWindow {
        let host = UIHostingController(rootView: content)
        // Opaque in UIKit too. Nothing is visible even if SwiftUI draws its first picture late.
        host.view.backgroundColor = .systemBackground
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .systemBackground
        window.rootViewController = host
        window.isHidden = true
        return window
    }
}

extension UIView {
    fileprivate var focusedView: UIView? {
        if isFirstResponder { return self }
        for view in subviews {
            if let found = view.focusedView { return found }
        }
        return nil
    }
}

private struct CoverContent: View {
    let cover: AppLock.Cover
    let lock: AppLock

    var body: some View {
        switch cover {
        case .none, .privacy: PrivacyCover()
        case .lockScreen: LockScreen(lock: lock)
        case .problem(let problem): VaultProblemView(problem: problem, lock: lock)
        }
    }
}

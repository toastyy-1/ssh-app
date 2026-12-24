import SwiftUI

@main
struct TernApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .sessionQuestions()
                .environment(model.vault)
                .environment(model.preferences)
                .environment(model.lock)
                .environment(model.sessions)
                .environment(model.updates)
                .environment(\.credentials, model.credentials)
                .environment(\.hardwareKeys, model.hardwareKeys)
                .preferredColorScheme(model.preferences.appearance.colorScheme)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: model.sceneBecameActive()
            case .inactive: model.lock.sceneBecameInactive()
            case .background: model.sceneEnteredBackground()
            @unknown default: model.lock.sceneBecameInactive()
            }
        }
    }
}

private final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Refuses keyboards from other apps. Such a keyboard can read each password and command.
    func application(
        _ application: UIApplication,
        shouldAllowExtensionPointIdentifier extensionPointIdentifier: UIApplication.ExtensionPointIdentifier
    ) -> Bool {
        extensionPointIdentifier != .keyboard
    }
}

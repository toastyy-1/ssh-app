import UIKit

/// Uses the time that iOS permits after the app leaves the screen, so that short interruptions do not break a session.
final class BackgroundTime {
    private var task: UIBackgroundTaskIdentifier = .invalid

    func begin() {
        guard task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "Open terminals") { [weak self] in
            // iOS stops the app if this handler does not end the task.
            self?.end()
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

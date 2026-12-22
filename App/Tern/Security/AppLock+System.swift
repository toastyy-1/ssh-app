import Foundation
import UIKit

extension AppLock {
    /// The lock of the real app, with the cover window and the lock signal of the iPhone.
    convenience init(vault: Vault, preferences: Preferences) {
        self.init(vault: vault, lockDelay: { preferences.lockDelay.timeAway })
        let window = CoverWindow()
        showCover = { [weak self] cover in
            guard let self else { return }
            window.show(cover, lock: self)
        }
        // UIKit posts this on the main thread. With the main queue, the block runs before `post` returns.
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.deviceWillLock() }
        }
    }
}

extension LockDelay {
    fileprivate var timeAway: Duration {
        switch self {
        case .immediately: .zero
        case .oneMinute: .seconds(60)
        case .fiveMinutes: .seconds(5 * 60)
        case .fifteenMinutes: .seconds(15 * 60)
        }
    }
}

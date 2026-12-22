import GameController
import SwiftUI

/// Knows if a hardware keyboard is connected. Then the key bar would only use space.
@Observable
final class HardwareKeyboard {
    static let shared = HardwareKeyboard()

    private(set) var isConnected = false

    private init() {
        #if DEBUG
        // The simulator uses the keyboard of the Mac. UI tests and screenshots need the key bar.
        if DemoOpener.isEnabled { return }
        #endif
        isConnected = GCKeyboard.coalesced != nil
        observe(.GCKeyboardDidConnect, isConnected: true)
        observe(.GCKeyboardDidDisconnect, isConnected: false)
    }

    private func observe(_ name: Notification.Name, isConnected: Bool) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isConnected = isConnected }
        }
    }
}

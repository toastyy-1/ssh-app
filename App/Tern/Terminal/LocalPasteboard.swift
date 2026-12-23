import Foundation
import UIKit
import UniformTypeIdentifiers

/// Puts text on the pasteboard. Use this for each copy in Tern. The text stays on this iPhone: Universal Clipboard does not
/// send it to other devices, and iOS removes it after ten minutes.
enum LocalPasteboard {
    /// The pasteboard after our last change. It tells our copies from the copies of system controls.
    private static var ownChangeCount = -1
    private static var observer: (any NSObjectProtocol)?

    static func copy(_ text: String) {
        defer { ownChangeCount = UIPasteboard.general.changeCount }
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 10 * 60)]
        )
    }

    /// The normal text fields of iOS copy without these limits, and an app cannot change that. So when a system control
    /// of Tern copies text, this puts the same text there again with the limits. iOS posts the notification only for
    /// changes that this app makes, so this never reads what another app copied.
    static func protectSystemCopies() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: UIPasteboard.changedNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let board = UIPasteboard.general
                guard board.changeCount != ownChangeCount, UIApplication.shared.applicationState == .active,
                    board.numberOfItems == 1, let text = board.string
                else { return }
                copy(text)
            }
        }
    }
}

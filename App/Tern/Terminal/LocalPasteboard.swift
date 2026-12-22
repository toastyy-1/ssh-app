import Foundation
import UIKit
import UniformTypeIdentifiers

/// The only way to put text on the pasteboard in Tern. The text stays on this iPhone: Universal Clipboard does not
/// send it to other devices, and iOS removes it after ten minutes.
enum LocalPasteboard {
    static func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 10 * 60)]
        )
    }
}

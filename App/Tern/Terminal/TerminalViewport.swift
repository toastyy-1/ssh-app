import SwiftUI
import UIKit

/// Shows the terminal view of a session. The session owns the view, so this only gives it a place on the screen.
struct TerminalViewport: UIViewRepresentable {
    let controller: TerminalController

    func makeUIView(context: Context) -> TerminalContainer { TerminalContainer() }

    func updateUIView(_ container: TerminalContainer, context: Context) {
        container.show(controller.view)
    }

    static func dismantleUIView(_ container: TerminalContainer, coordinator: ()) {
        container.show(nil)
    }
}

final class TerminalContainer: UIView {
    private weak var content: UIView?

    func show(_ view: UIView?) {
        guard view !== content || view?.superview !== self else { return }
        // A different screen can already show the old view. Then it is not ours to remove.
        if let content, content.superview === self { content.removeFromSuperview() }
        content = view
        if let view {
            addSubview(view)
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // During an animation SwiftUI can give a size of zero. The server must not get a terminal with one column.
        guard let content, content.superview === self, bounds.width > 40, bounds.height > 40 else { return }
        if content.frame != bounds { content.frame = bounds }
    }
}

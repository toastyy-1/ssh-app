import Foundation
import TernSSH
import TernTerm

/// Every function through which the emulator acts for the server. `README.md` has the reasons.
extension TerminalController: TerminalViewDelegate {
    func send(source: TerminalView, data: ArraySlice<UInt8>) { onInput(Array(data)) }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { onResize(size) }

    /// The session cleans the title.
    func setTerminalTitle(source: TerminalView, title: String) { onTitle(title) }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) { activateLink(request.link) }

    func bell(source: TerminalView, style: BellStyle) { bell() }

    func clipboardCopy(source: TerminalView, content: Data) { serverSetClipboard([UInt8](content)) }

    /// The server never reads the pasteboard.
    func clipboardRead(source: TerminalView) -> Data? { nil }

    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities { [] }

    /// Proprietary sequences, for example file downloads (OSC 1337 File=). Tern ignores them.
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

    /// Tern does not use the folder that the server reports.
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    /// A server could copy the look of a message from the system (OSC 9 and 777). Tern ignores them.
    func notification(source: TerminalView, title: String, body: String) {}

    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

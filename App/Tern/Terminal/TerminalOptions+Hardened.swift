import TernTerm

extension TerminalOptions {
    /// The options of the emulator with all functions off that a hostile server could use. See `README.md`.
    static func hardened(scrollback: Int) -> TerminalOptions {
        TerminalOptions(
            termName: "xterm-256color",
            scrollback: scrollback,
            // Images go through system decoders. Decoders for untrusted data have many security problems, and a
            // terminal works without images.
            enableSixelReported: false,
            kittyGraphics: KittyGraphicsConfiguration(storageLimitBytesPerScreen: 0, localMediaPolicy: []),
            inlineImages: InlineImageConfiguration(
                maximumPixelDimension: 0, maximumDecodedBytes: 0, maximumDisplayDimension: 0, maximumDisplayRows: 0),
            featureReport: nil,
            // The default is 65 MB. One sequence must not use that much memory.
            maximumOscBytes: 1024 * 1024,
            // The server can never read or write the pasteboard with the Kitty protocol (OSC 5522).
            kittyClipboardPolicy: [],
            // This report lets a program read text that a different program wrote on the screen.
            enableRectangularAreaChecksum: false
        )
    }
}

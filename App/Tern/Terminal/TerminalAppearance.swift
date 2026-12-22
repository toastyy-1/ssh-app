/// The settings that change how a terminal looks.
nonisolated struct TerminalAppearance: Equatable {
    var theme: TerminalTheme
    var fontSize: Double
    var cursorStyle: CursorStyle
    var cursorBlinks: Bool
    var scrollbackLines: Int

    @MainActor init(_ preferences: Preferences) {
        theme = .named(preferences.themeID)
        fontSize = preferences.fontSize
        cursorStyle = preferences.cursorStyle
        cursorBlinks = preferences.cursorBlinks
        scrollbackLines = preferences.scrollbackLines
    }
}

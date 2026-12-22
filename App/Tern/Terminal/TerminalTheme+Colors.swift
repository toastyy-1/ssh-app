nonisolated extension TerminalTheme {
    /// `Preferences.defaultThemeID` has this id.
    static let ternDark = TerminalTheme(
        id: "tern", name: "Tern Dark", isDark: true,
        palette: Palette(
            background: 0x0B0F16, foreground: 0xDCE3EC, cursor: 0x5AC8FA, selection: 0x24405C,
            ansi: [
                0x1C2430, 0xFF6B6B, 0x5FD38D, 0xF2C55C, 0x5EA8FF, 0xC792EA, 0x56D4DD, 0xC5CEDA,
                0x66758A, 0xFF8F8F, 0x86E5AB, 0xFFDA85, 0x8CC2FF, 0xDDB3F5, 0x85E6ED, 0xF4F7FB,
            ]))

    static let ternLight = TerminalTheme(
        id: "tern-light", name: "Tern Light", isDark: false,
        palette: Palette(
            background: 0xFAFBFD, foreground: 0x1D2733, cursor: 0x007AFF, selection: 0xC6DDF7,
            ansi: [
                0x1D2733, 0xC42B35, 0x1E7F45, 0x8F6400, 0x1163C7, 0x8A3FB8, 0x0B7285, 0x5D6B7C,
                0x6B7889, 0xA81E28, 0x17683A, 0x785300, 0x0D52A6, 0x73309C, 0x095D6D, 0x354252,
            ]))

    static let solarizedDark = TerminalTheme(
        id: "solarized-dark", name: "Solarized Dark", isDark: true,
        palette: Palette(
            background: 0x002B36, foreground: 0x93A1A1, cursor: 0x93A1A1, selection: 0x0F4956,
            ansi: [
                0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5,
                0x586E75, 0xCB4B16, 0x586E75, 0x657B83, 0x839496, 0x6C71C4, 0x93A1A1, 0xFDF6E3,
            ]))

    static let solarizedLight = TerminalTheme(
        id: "solarized-light", name: "Solarized Light", isDark: false,
        palette: Palette(
            background: 0xFDF6E3, foreground: 0x586E75, cursor: 0x586E75, selection: 0xE0DAC5,
            ansi: [
                0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5,
                0x002B36, 0xCB4B16, 0x586E75, 0x657B83, 0x839496, 0x6C71C4, 0x93A1A1, 0xFDF6E3,
            ]))

    static let nord = TerminalTheme(
        id: "nord", name: "Nord", isDark: true,
        palette: Palette(
            background: 0x2E3440, foreground: 0xD8DEE9, cursor: 0xD8DEE9, selection: 0x4C566A,
            ansi: [
                0x3B4252, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x88C0D0, 0xE5E9F0,
                0x4C566A, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x8FBCBB, 0xECEFF4,
            ]))

    static let dracula = TerminalTheme(
        id: "dracula", name: "Dracula", isDark: true,
        palette: Palette(
            background: 0x282A36, foreground: 0xF8F8F2, cursor: 0xF8F8F2, selection: 0x44475A,
            ansi: [
                0x21222C, 0xFF5555, 0x50FA7B, 0xF1FA8C, 0xBD93F9, 0xFF79C6, 0x8BE9FD, 0xF8F8F2,
                0x6272A4, 0xFF6E6E, 0x69FF94, 0xFFFFA5, 0xD6ACFF, 0xFF92DF, 0xA4FFFF, 0xFFFFFF,
            ]))

    static let gruvboxDark = TerminalTheme(
        id: "gruvbox-dark", name: "Gruvbox Dark", isDark: true,
        palette: Palette(
            background: 0x282828, foreground: 0xEBDBB2, cursor: 0xEBDBB2, selection: 0x504945,
            ansi: [
                0x282828, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xA89984,
                0x928374, 0xFB4934, 0xB8BB26, 0xFABD2F, 0x83A598, 0xD3869B, 0x8EC07C, 0xEBDBB2,
            ]))

    /// Black on white with dark colours, for bright light and for people who need high contrast.
    static let paper = TerminalTheme(
        id: "paper", name: "Paper", isDark: false,
        palette: Palette(
            background: 0xFFFFFF, foreground: 0x000000, cursor: 0x000000, selection: 0xB4D5FE,
            ansi: [
                0x000000, 0x9E0000, 0x005C00, 0x6B4700, 0x0033A0, 0x75007A, 0x005763, 0x4A4A4A,
                0x5A5A5A, 0xB00000, 0x006B00, 0x7A5200, 0x003DBF, 0x8A008F, 0x006674, 0x1F1F1F,
            ]))
}

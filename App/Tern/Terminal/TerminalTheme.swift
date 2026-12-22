import SwiftUI

/// The colours of a terminal. ``Preferences`` stores only the id.
nonisolated struct TerminalTheme: Identifiable, Hashable, Sendable {
    /// A colour as a hex number, `0xRRGGBB`. The emulator needs the numbers, and SwiftUI needs a `Color`.
    struct RGB: Hashable, Sendable {
        let hex: UInt32

        init(_ hex: UInt32) { self.hex = hex }

        var red: UInt8 { UInt8((hex >> 16) & 0xff) }
        var green: UInt8 { UInt8((hex >> 8) & 0xff) }
        var blue: UInt8 { UInt8(hex & 0xff) }

        var color: Color {
            Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
        }
    }

    struct Palette: Hashable, Sendable {
        let background, foreground, cursor, selection: RGB
        /// The 16 ANSI colours: 8 normal and 8 bright.
        let ansi: [RGB]

        init(background: UInt32, foreground: UInt32, cursor: UInt32, selection: UInt32, ansi: [UInt32]) {
            self.background = RGB(background)
            self.foreground = RGB(foreground)
            self.cursor = RGB(cursor)
            self.selection = RGB(selection)
            self.ansi = ansi.map(RGB.init)
        }
    }

    let id: String
    let name: String
    let isDark: Bool
    let palette: Palette

    var backgroundColor: Color { palette.background.color }
    var foregroundColor: Color { palette.foreground.color }
    var cursorColor: Color { palette.cursor.color }
    var selectionColor: Color { palette.selection.color }

    /// - Parameter index: 0 to 15. Another number gives the text colour.
    func ansiColor(_ index: Int) -> Color {
        palette.ansi.indices.contains(index) ? palette.ansi[index].color : foregroundColor
    }

    var colorScheme: ColorScheme { isDark ? .dark : .light }

    /// The theme with this id, or the default theme.
    static func named(_ id: String) -> TerminalTheme {
        all.first { $0.id == id } ?? ternDark
    }

    static let all = [
        ternDark, ternLight, solarizedDark, solarizedLight, nord, dracula, gruvboxDark, paper,
    ]
}

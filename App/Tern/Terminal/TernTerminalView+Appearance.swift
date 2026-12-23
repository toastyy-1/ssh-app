import TernTerm
import UIKit

extension TernTerminalView {
    func apply(_ theme: TerminalTheme) {
        let palette = theme.palette
        nativeBackgroundColor = palette.background.uiColor
        nativeForegroundColor = palette.foreground.uiColor
        caretColor = palette.cursor.uiColor
        caretTextColor = palette.background.uiColor
        selectedTextBackgroundColor = palette.selection.uiColor
        selectedTextForegroundColor = palette.foreground.uiColor
        selectionHandleColor = palette.cursor.uiColor
        installColors(
            palette.ansi.map { Color(red8: UInt16($0.red), green8: UInt16($0.green), blue8: UInt16($0.blue)) })
        // Programs that asked for it learn if the background is dark.
        updateColorScheme(theme.isDark ? .dark : .light)
        keyboardAppearance = theme.isDark ? .dark : .light
        indicatorStyle = theme.isDark ? .white : .black
        // SwiftTerm draws empty cells transparent, above the layer colour that `nativeBackgroundColor` sets. In an opaque
        // view, transparent becomes black. `UIView.backgroundColor` makes the view opaque, so do not set it here.
        isOpaque = false
    }

    func applyCursor(_ style: CursorStyle, blinks: Bool) {
        switch style {
        case .block: setCursorStyle(blinks ? .blinkBlock : .steadyBlock)
        case .bar: setCursorStyle(blinks ? .blinkBar : .steadyBar)
        case .underline: setCursorStyle(blinks ? .blinkUnderline : .steadyUnderline)
        }
    }
}

extension TerminalTheme.RGB {
    nonisolated var uiColor: UIColor {
        UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }
}

import TernTerm
import UIKit

/// Draws a small picture of a terminal. A view outside a window has no current picture, so this uses the text and the
/// colours of the emulator and not the view.
enum TerminalThumbnail {
    private static let maximumColumns = 60
    private static let maximumRows = 40
    private static let fontSize: CGFloat = 8
    private static let margin: CGFloat = 8

    static func image(of controller: TerminalController, theme: TerminalTheme) -> UIImage? {
        guard let snapshot = controller.view.terminalContentSnapshot(region: .viewport) else { return nil }
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let cell = CGSize(width: ("0" as NSString).size(withAttributes: [.font: font]).width, height: font.lineHeight)
        let columns = min(max(snapshot.dimensions.cols, 1), maximumColumns)
        let rows = min(max(snapshot.dimensions.rows, 1), maximumRows)
        let size = CGSize(
            width: CGFloat(columns) * cell.width + 2 * margin, height: CGFloat(rows) * cell.height + 2 * margin)
        let colors = ThumbnailColors(theme: theme, palette: snapshot.palette)

        return UIGraphicsImageRenderer(size: size).image { context in
            theme.palette.background.uiColor.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (row, line) in snapshot.rows.prefix(rows).enumerated() {
                let y = margin + CGFloat(row) * cell.height
                for (column, content) in line.cells.prefix(columns).enumerated() {
                    let origin = CGPoint(x: margin + CGFloat(column) * cell.width, y: y)
                    let (foreground, background) = colors.pair(for: content.attribute)
                    if let background {
                        background.setFill()
                        context.fill(CGRect(origin: origin, size: cell))
                    }
                    if !content.isBlank, content.text != " " {
                        (content.text as NSString).draw(
                            at: origin, withAttributes: [.font: font, .foregroundColor: foreground])
                    }
                }
            }
        }
    }
}

private struct ThumbnailColors {
    let theme: TerminalTheme
    let palette: [Color]

    /// The background is nil for the normal background.
    func pair(for attribute: Attribute) -> (foreground: UIColor, background: UIColor?) {
        let foreground = color(attribute.fg)
        let background = color(attribute.bg)
        if attribute.style.contains(.inverse) {
            return (background ?? theme.palette.background.uiColor, foreground ?? theme.palette.foreground.uiColor)
        }
        let text = foreground ?? theme.palette.foreground.uiColor
        return (attribute.style.contains(.dim) ? text.withAlphaComponent(0.6) : text, background)
    }

    /// Nil for the default colours.
    private func color(_ color: Attribute.Color) -> UIColor? {
        switch color {
        case .ansi256(let code):
            let index = Int(code)
            if index < theme.palette.ansi.count { return theme.palette.ansi[index].uiColor }
            guard index < palette.count else { return nil }
            let value = palette[index]
            return UIColor(
                red: CGFloat(value.red) / 65535, green: CGFloat(value.green) / 65535,
                blue: CGFloat(value.blue) / 65535, alpha: 1)
        case .trueColor(let red, let green, let blue):
            return UIColor(
                red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
        case .defaultColor, .defaultInvertedColor:
            return nil
        }
    }
}

import SwiftUI

/// A few lines of a terminal, for the settings. It uses the real colours and the real text size.
struct TerminalSample: View {
    let theme: TerminalTheme
    let fontSize: Double
    var cursorStyle = CursorStyle.block
    var cursorBlinks = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            line("ana@web", 2, " ~ ", 4, "ls")
            line("docs  ", 4, "notes.txt  ", nil, "deploy.sh", 2)
            HStack(spacing: 0) {
                line("ana@web", 2, " ~ ", 4, "")
                cursor
            }
        }
        .font(.system(size: fontSize, design: .monospaced))
        .lineLimit(1)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.backgroundColor)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample text")
    }

    /// Three parts with the number of their ANSI colour. Nil is the normal text colour.
    private func line(
        _ first: String, _ firstColor: Int?, _ second: String, _ secondColor: Int?, _ third: String,
        _ thirdColor: Int? = nil
    ) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: first).foregroundStyle(color(firstColor))
            Text(verbatim: second).foregroundStyle(color(secondColor))
            Text(verbatim: third).foregroundStyle(color(thirdColor))
        }
    }

    private func color(_ number: Int?) -> Color {
        number.map(theme.ansiColor) ?? theme.foregroundColor
    }

    private var cursor: some View {
        // The width of one monospaced character is about 0.6 of the text size.
        let width = fontSize * 0.6
        let height = fontSize * 1.2
        return Rectangle()
            .fill(theme.cursorColor)
            .frame(
                width: cursorStyle == .bar ? 2 : width,
                height: cursorStyle == .underline ? 2 : height
            )
            .frame(width: width, height: height, alignment: cursorStyle == .underline ? .bottomLeading : .leading)
            .phaseAnimator(cursorBlinks && !reduceMotion ? [1.0, 0.0] : [1.0]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
            // A running animation keeps its phases, so a change needs a new view.
            .id(cursorBlinks && !reduceMotion)
    }
}

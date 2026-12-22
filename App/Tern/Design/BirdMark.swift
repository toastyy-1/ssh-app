import SwiftUI

/// The picture of the app icon. An app cannot show its own icon asset, so this draws the same shapes as
/// `scripts/make-icon.py`, on a canvas of 1024 points.
struct BirdMark: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(colors: [Self.top, Self.bottom], startPoint: .top, endPoint: .bottom)
            Self.wings.fill(LinearGradient(colors: [.white, Self.shade], startPoint: .top, endPoint: .bottom))
            Self.accents.fill(Self.orange)
        }
        .frame(width: 1024, height: 1024)
        .scaleEffect(size / 1024)
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.23, style: .continuous))
        .accessibilityHidden(true)
    }

    private static let top = Color(red: 0.09, green: 0.17, blue: 0.29)
    private static let bottom = Color(red: 0.02, green: 0.04, blue: 0.09)
    private static let shade = Color(red: 0.69, green: 0.82, blue: 0.94)
    private static let orange = Color(red: 1, green: 0.48, blue: 0.27)

    private static let wings = Path { path in
        let head = CGPoint(x: 640, y: 486)
        path.move(to: CGPoint(x: 232, y: 236))
        path.addCurve(to: head, control1: CGPoint(x: 400, y: 262), control2: CGPoint(x: 560, y: 350))
        path.addCurve(
            to: CGPoint(x: 232, y: 236), control1: CGPoint(x: 520, y: 452), control2: CGPoint(x: 410, y: 420)
        )
        path.closeSubpath()
        // This wing goes in the opposite direction, so that the shapes add up where they meet.
        path.move(to: CGPoint(x: 280, y: 752))
        path.addCurve(to: head, control1: CGPoint(x: 400, y: 590), control2: CGPoint(x: 505, y: 520))
        path.addCurve(
            to: CGPoint(x: 280, y: 752), control1: CGPoint(x: 560, y: 620), control2: CGPoint(x: 420, y: 716)
        )
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: 548, y: 454, width: 124, height: 72))
    }

    private static let accents = Path { path in
        path.addLines([
            CGPoint(x: 648, y: 466), CGPoint(x: 760, y: 497), CGPoint(x: 648, y: 514), CGPoint(x: 660, y: 490),
        ])
        path.closeSubpath()
        path.addRoundedRect(
            in: CGRect(x: 596, y: 704, width: 216, height: 48), cornerSize: CGSize(width: 24, height: 24)
        )
    }
}

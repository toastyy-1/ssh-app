import Foundation
import Observation
import SwiftUI

/// Four arrow keys in one round control. Drag in a direction to repeat the key. A longer drag is faster. A tap near an
/// edge presses the key one time.
struct ArrowPad: View {
    let controller: TerminalController

    @Environment(Preferences.self) private var preferences
    @State private var repeater = ArrowRepeater()
    /// SwiftUI resets this also if the system cancels the gesture. Without it, a key could repeat without end.
    @GestureState private var isTouched = false

    private static let size: CGFloat = 48

    var body: some View {
        ZStack {
            arrow(.up, "chevron.up", x: 0, y: -1)
            arrow(.down, "chevron.down", x: 0, y: 1)
            arrow(.left, "chevron.left", x: -1, y: 0)
            arrow(.right, "chevron.right", x: 1, y: 0)
        }
        .font(.system(size: 11, weight: .bold))
        .frame(width: Self.size, height: Self.size)
        .contentShape(.circle)
        .glassEffect(.regular.interactive(), in: .circle)
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, isTouched, _ in isTouched = true }
                .onChanged { repeater.drag(x: $0.translation.width, y: $0.translation.height) }
                .onEnded { value in
                    let distance = hypot(value.translation.width, value.translation.height)
                    if !repeater.didDrag, distance < ArrowPadMath.dragThreshold { tap(at: value.startLocation) }
                    repeater.stop()
                }
        )
        .onChange(of: isTouched) { _, isTouched in
            if !isTouched { repeater.stop() }
        }
        .onAppear { repeater.press = { controller.press($0.key) } }
        .onDisappear { repeater.stop() }
        .sensoryFeedback(.selection, trigger: repeater.count) { _, _ in preferences.hapticsEnabled }
        .accessibilityElement()
        .accessibilityLabel("Arrow keys")
        .accessibilityAction(named: "Up") { controller.press(.up) }
        .accessibilityAction(named: "Down") { controller.press(.down) }
        .accessibilityAction(named: "Left") { controller.press(.left) }
        .accessibilityAction(named: "Right") { controller.press(.right) }
        .accessibilityIdentifier("keybar.arrows")
    }

    private func arrow(_ direction: ArrowDirection, _ symbol: String, x: CGFloat, y: CGFloat) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(repeater.direction == direction ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .offset(x: x * 14, y: y * 14)
    }

    private func tap(at point: CGPoint) {
        // A touch in the middle has no clear direction.
        let direction = ArrowPadMath.direction(
            x: point.x - Self.size / 2, y: point.y - Self.size / 2, threshold: 6)
        if let direction { repeater.pressOnce(direction) }
    }
}

/// Repeats an arrow key while the finger is down.
@Observable
final class ArrowRepeater {
    private(set) var direction: ArrowDirection?
    /// The number of key presses, for the haptic feedback.
    private(set) var count = 0
    @ObservationIgnored private(set) var didDrag = false
    @ObservationIgnored var press: (ArrowDirection) -> Void = { _ in }

    @ObservationIgnored private var distance = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?

    func drag(x: Double, y: Double) {
        distance = hypot(x, y)
        guard let new = ArrowPadMath.direction(x: x, y: y) else {
            // Back in the middle: pause, but this is still a drag.
            pause()
            return
        }
        didDrag = true
        guard new != direction else { return }
        pause()
        direction = new
        task = Task { await repeatKey(new) }
    }

    func pressOnce(_ direction: ArrowDirection) {
        count += 1
        press(direction)
    }

    func stop() {
        pause()
        didDrag = false
    }

    private func pause() {
        task?.cancel()
        task = nil
        if direction != nil { direction = nil }
    }

    private func repeatKey(_ direction: ArrowDirection) async {
        pressOnce(direction)
        // The first pause is longer, so that a short drag gives one key.
        try? await Task.sleep(for: .milliseconds(300))
        while !Task.isCancelled {
            pressOnce(direction)
            try? await Task.sleep(for: .seconds(ArrowPadMath.interval(distance: distance)))
        }
    }
}

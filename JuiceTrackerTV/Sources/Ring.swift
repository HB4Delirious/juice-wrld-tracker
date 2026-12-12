import GameController

/// The Siri Remote's clickpad as an iPod click wheel: circle your thumb around the outer ring and `onTurn` gets how far
/// it went (radians, clockwise positive). The remote reports where the thumb is through GameController; arrows, swipes
/// and clicks still reach the focus engine as usual.
@MainActor final class RingWheel {
    static let shared = RingWheel()
    var onTurn: ((Double) -> Void)?
    private var last: Double?

    private init() {
        assert(abs(Self.turn(from: 3.1, to: -3.1) - -0.0832) < 0.001 && abs(Self.turn(from: 0.2, to: 0.1) - 0.1) < 1e-9) // across ±π, and clockwise > 0
        GCController.controllers().forEach(hook)
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            MainActor.assumeIsolated { (note.object as? GCController).map(RingWheel.shared.hook) }
        }
    }

    private func hook(_ controller: GCController) {
        guard let pad = controller.microGamepad else { return }
        pad.reportsAbsoluteDpadValues = true // where the thumb is, not how far it moved
        pad.dpad.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated { RingWheel.shared.moved(x: Double(x), y: Double(y)) }
        }
    }

    private func moved(x: Double, y: Double) {
        guard (x * x + y * y).squareRoot() > 0.55 else { last = nil; return } // only the outer ring; lifting the thumb reads as the middle
        let angle = atan2(y, x)
        if let last { onTurn?(Self.turn(from: last, to: angle)) }
        last = angle
    }

    /// How far the thumb turned between two angles, the short way round; clockwise (angle falling) is positive.
    static func turn(from a: Double, to b: Double) -> Double {
        var d = b - a
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        return -d
    }
}

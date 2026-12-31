import SwiftUI
import UIKit

/// A tap, or a finger that slides over a grid of days, inside a scroll view that must still scroll.
/// SwiftUI's own `DragGesture(minimumDistance: 0)` takes the touch from the scroll view; this one gives up as soon as the finger scrolls.
struct ScrubGesture: UIGestureRecognizerRepresentable {
    enum Phase { case tapped, began, moved, ended, cancelled }
    /// How long the finger rests before the slide starts.
    var hold: TimeInterval = 0.15
    /// Also starts at once when the finger moves sideways.
    var sideways = true
    /// Gives the points on the screen, not in the view.
    var global = false
    var action: (Phase, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> ScrubRecognizer { ScrubRecognizer() }
    func updateUIGestureRecognizer(_ recognizer: ScrubRecognizer, context: Context) {
        recognizer.hold = hold
        recognizer.sideways = sideways
    }
    func handleUIGestureRecognizerAction(_ recognizer: ScrubRecognizer, context: Context) {
        let point = global ? context.converter.location(in: .global) : context.converter.localLocation
        switch recognizer.state {
        case .began: action(.began, point)
        case .changed: action(.moved, point)
        case .ended: action(recognizer.isTap ? .tapped : .ended, point)
        case .cancelled: action(.cancelled, point)
        default: break
        }
    }
}

final class ScrubRecognizer: UIGestureRecognizer {
    var hold: TimeInterval = 0.15
    var sideways = true
    private(set) var isTap = false
    private var start = CGPoint.zero
    private var timer: Task<Void, Never>?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard numberOfTouches == 1 else { state = state == .possible ? .failed : .cancelled; return }
        isTap = false
        start = location(in: nil)
        timer = Task { [weak self, hold] in
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled, let self, self.state == .possible else { return }
            self.state = .began
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { state = .changed; return }
        let point = location(in: nil), dx = abs(point.x - start.x), dy = abs(point.y - start.y)
        guard max(dx, dy) > 8 else { return }
        state = sideways && dx > dy ? .began : .failed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        isTap = state == .possible
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = state == .possible ? .failed : .cancelled }
    override func reset() { timer?.cancel(); timer = nil }
}

#if canImport(UIKit)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The signature pad's stroke, decided in its first few points: a start that
/// moves mostly sideways draws, as does one that rests a moment before moving
/// (a finger held on the pad means to sign) and a tap (a dot). A quick start
/// that moves mostly up or down fails at once, so the sheet's scroll view takes
/// it and scrolls. Once it draws it holds the touch, and the sheet stays put.
struct SignatureStrokeGesture: UIGestureRecognizerRepresentable {
    /// Where the stroke starts, in the pad's own space.
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        Recognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: Recognizer, context: Context) {
        let local = context.converter.localLocation
        switch recognizer.state {
        case .began:
            // Draw from where the finger landed, not from where the stroke
            // was recognised a few points on.
            began(CGPoint(x: local.x - recognizer.travel.x, y: local.y - recognizer.travel.y))
            moved(local)
        case .changed:
            moved(local)
        case .ended:
            // A tap ends straight from `.possible`: its dot.
            if !recognizer.drew { began(local) }
            ended()
        case .cancelled, .failed:
            ended()
        default:
            break
        }
    }

    final class Recognizer: UIGestureRecognizer {
        /// How far the finger moves before the stroke is decided.
        private static let slop: CGFloat = 4
        /// How long a finger rests before a start in any direction draws.
        private static let hold: TimeInterval = 0.15

        private var start: (point: CGPoint, time: TimeInterval)?
        /// From the touch-down to the current point, in the recognizer's view.
        private(set) var travel: CGPoint = .zero
        /// Whether this touch drew a stroke, rather than ending as a tap.
        private(set) var drew = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            // One finger signs; a second is a pinch or a two-finger scroll.
            guard start == nil, touches.count == 1, let touch = touches.first else {
                state = state == .possible ? .failed : .cancelled
                return
            }
            start = (touch.location(in: view), touch.timestamp)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesMoved(touches, with: event)
            guard let start, let touch = touches.first else { return }
            let point = touch.location(in: view)
            travel = CGPoint(x: point.x - start.point.x, y: point.y - start.point.y)
            switch state {
            case .possible:
                guard hypot(travel.x, travel.y) >= Self.slop else { return }
                let held = touch.timestamp - start.time >= Self.hold
                if held || abs(travel.x) >= abs(travel.y) {
                    drew = true
                    state = .began
                } else {
                    state = .failed
                }
            case .began, .changed:
                state = .changed
            default:
                break
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesEnded(touches, with: event)
            switch state {
            case .possible, .began, .changed: state = .ended
            default: break
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesCancelled(touches, with: event)
            state = state == .possible ? .failed : .cancelled
        }

        override func reset() {
            super.reset()
            start = nil
            travel = .zero
            drew = false
        }
    }
}
#endif

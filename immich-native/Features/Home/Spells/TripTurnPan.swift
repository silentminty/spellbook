import SwiftUI
import UIKit

/// Turns the trip's map with a drag. A drag that starts at the edge of the screen is left to the swipe back, which a
/// SwiftUI `DragGesture` on the map would take too.
struct TripTurnPan: UIGestureRecognizerRepresentable {
    /// How far the finger has moved sideways.
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: onChanged(pan.translation(in: pan.view).x)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }

    /// Whether a finger that goes down at `x` is for the swipe back.
    nonisolated static func isAtEdge(_ x: CGFloat, width: CGFloat, rightToLeft: Bool) -> Bool {
        (rightToLeft ? width - x : x) < 32
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ pan: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window = touch.window else { return true }
            return !TripTurnPan.isAtEdge(
                touch.location(in: window).x, width: window.bounds.width,
                rightToLeft: window.effectiveUserInterfaceLayoutDirection == .rightToLeft)
        }

        /// Scrolling, and swiping back from the middle of the page, wait until this drag has given up.
        func gestureRecognizer(_ pan: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool
        {
            if let scroll = other.view as? UIScrollView { return other === scroll.panGestureRecognizer }
            let responders = sequence(first: pan.view as UIResponder?, next: { $0?.next })
            let stack = responders.lazy.compactMap { $0 as? UINavigationController }.first
            return stack != nil && other === stack?.interactiveContentPopGestureRecognizer
        }
    }
}

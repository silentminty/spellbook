import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Recognizes a drag that starts sideways before the ancestor ScrollView can claim it; a drag that
/// starts up or down scrolls as usual. `update` gets the translation and whether the drag is over. The last
/// translation is the whole way from where the finger went down to where it was lifted, or zero when the
/// drag was canceled.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    let update: (CGSize, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(update) }

    func makeUIGestureRecognizer(context: Context) -> FingerPan {
        let pan = FingerPan()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        let coordinator = context.coordinator
        pan.onReset = { coordinator.reset(lifted: $0) }
        return pan
    }

    func updateUIGestureRecognizer(_ pan: FingerPan, context: Context) {
        context.coordinator.update = update
    }

    func handleUIGestureRecognizerAction(_ pan: FingerPan, context: Context) {
        context.coordinator.update = update
        switch pan.state {
        case .began, .changed:
            let translation = pan.translation(in: pan.view)
            context.coordinator.drag(CGSize(width: translation.x, height: translation.y))
        case .ended: context.coordinator.end(pan.travel)
        case .cancelled, .failed: context.coordinator.end(.zero)
        default: break
        }
    }

    /// Passes a drag on, and sees to it that each one ends exactly once.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var update: (CGSize, Bool) -> Void
        private var isDragging = false
        private var hasEnded = false

        init(_ update: @escaping (CGSize, Bool) -> Void) { self.update = update }

        func drag(_ translation: CGSize) {
            isDragging = true
            update(translation, false)
        }

        func end(_ translation: CGSize) {
            guard !hasEnded else { return }
            isDragging = false
            hasEnded = true
            update(translation, true)
        }

        /// The recognizer is done with a touch. `lifted` is how far the finger went if that was a sideways swipe.
        /// A swipe that began and ended while the main thread was busy may not have called the action at all.
        func reset(lifted: CGSize?) {
            if let lifted { end(lifted) } else if isDragging { end(.zero) }
            hasEnded = false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? FingerPan else { return false }
            // Not `translation(in:)`: it leaves out the first 10 points or so, so it can still be zero here when
            // the finger moves slowly.
            return LibraryDragSelect.startsPainting(translation: CGPoint(x: pan.travel.width, y: pan.travel.height))
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
    }

    /// A pan that measures how far its finger really went. `translation(in:)` stops at the last move the
    /// recognizer handled, so a quick flick seems much shorter than it was.
    final class FingerPan: UIPanGestureRecognizer {
        /// From where the finger went down to where it is, or was lifted.
        private(set) var travel: CGSize = .zero
        /// Called when a touch is over, with its travel if the recognizer recognized it to the end.
        var onReset: (CGSize?) -> Void = { _ in }

        private var finger: UITouch?
        private var start: CGPoint = .zero
        private var isLifted = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            let isFirst = finger == nil
            let finger = finger ?? touches.first
            // Only the first finger counts, whatever others do.
            for touch in touches where touch !== finger { ignore(touch, for: event) }
            guard isFirst, let finger else { return }
            self.finger = finger
            start = finger.location(in: view?.window)
            travel = .zero
            super.touchesBegan([finger], with: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            measure()
            super.touchesMoved(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            measure()
            // A flick within one frame comes without a single move: its lift is the only one.
            if state == .possible { super.touchesMoved(touches, with: event) }
            super.touchesEnded(touches, with: event)
            isLifted = state == .ended
        }

        override func reset() {
            super.reset()
            onReset(isLifted ? travel : nil)
            finger = nil
            isLifted = false
        }

        // In the window's points, because the view itself may move along with the finger.
        private func measure() {
            guard let finger else { return }
            let point = finger.location(in: view?.window)
            travel = CGSize(width: point.x - start.x, height: point.y - start.y)
        }
    }
}

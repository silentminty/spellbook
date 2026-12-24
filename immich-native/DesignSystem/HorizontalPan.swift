import SwiftUI
import UIKit

/// Recognizes a drag that starts sideways before the ancestor ScrollView can claim it; a drag that
/// starts up or down scrolls as usual. `update` gets the translation and whether the drag is over.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    let update: (CGSize, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let translation = pan.translation(in: pan.view)
        let size = CGSize(width: translation.x, height: translation.y)
        switch pan.state {
        case .began, .changed: update(size, false)
        case .ended: update(size, true)
        case .cancelled, .failed: update(.zero, true)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return LibraryDragSelect.startsPainting(translation: pan.translation(in: pan.view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
    }
}

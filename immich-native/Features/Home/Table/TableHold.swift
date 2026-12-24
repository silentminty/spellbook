import SwiftUI
import UIKit

// Picking things up on the table: the touch and hold, the drag that follows it, and how objects look
// meanwhile. The rules are in `Derive/TableMoves.swift`.

/// How far the lifted object has been dragged. Only that object reads it, so nothing else on the table
/// updates while the finger moves.
@Observable final class TableDrag {
    var translation: CGSize = .zero
}

/// The table's own view inside its scroll view, to read touches in the table's points and to scroll along.
final class TableProbe {
    weak var view: UIView?
}

struct TableProbeView: UIViewRepresentable {
    let probe: TableProbe

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        probe.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}

/// One touch and hold for the whole table. What it takes hold of is decided once, when it begins, so a
/// hold on an object never also counts as a hold on the table. Taps, the pile's swipe and scrolling are
/// left to their own gestures: they have all moved or lifted before the hold is long enough.
struct TableHoldGesture: UIGestureRecognizerRepresentable {
    static let duration: TimeInterval = 0.33

    let probe: TableProbe
    let drag: TableDrag
    /// What a hold at a point of the table takes hold of; nil for nothing.
    let touch: (CGPoint) -> TableTouch?
    /// Lifts an object and says how far a drag may take it.
    let lift: (TableObject) -> (CGSize) -> CGSize
    /// The bare table was held.
    let bare: () -> Void
    /// The object was let go that far from where it was lifted.
    let drop: (TableObject, CGSize) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(self) }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = Self.duration
        hold.delegate = context.coordinator
        return hold
    }

    func updateUIGestureRecognizer(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.table = self
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.table = self
        context.coordinator.handle(hold)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var table: TableHoldGesture

        /// An object in the hand.
        private struct Held {
            let object: TableObject
            let limit: (CGSize) -> CGSize
            /// Where it was taken, on the table and in the window.
            let start, startInWindow: CGPoint
            /// Where the finger is, in the window.
            var finger: CGPoint
        }

        private var held: Held?
        private var link: CADisplayLink?
        /// The gestures this touch also has going.
        private let others = NSHashTable<UIGestureRecognizer>.weakObjects()

        init(_ table: TableHoldGesture) { self.table = table }

        private func point(_ inWindow: CGPoint) -> CGPoint? { table.probe.view?.convert(inWindow, from: nil) }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            others.removeAllObjects()
            return true
        }

        // SwiftUI's own gestures (an object's button, a tap) begin as soon as the finger is down, so the
        // hold has to run alongside them, and cancels them when it takes. Never alongside a pan: a finger
        // that scrolls the table or swipes the pile isn't holding.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard !(other is UIPanGestureRecognizer), !(other.view is UIScrollView), !(other.view is UIWindow) else {
                return false
            }
            others.add(other)
            return true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            point(recognizer.location(in: nil)).flatMap(table.touch) != nil
        }

        /// So nothing opens when the finger that held comes up.
        private func cancelOthers() {
            for other in others.allObjects {
                other.isEnabled = false
                other.isEnabled = true
            }
            others.removeAllObjects()
        }

        func handle(_ hold: UILongPressGestureRecognizer) {
            let finger = hold.location(in: nil)
            switch hold.state {
            case .began:
                guard let start = point(finger), let target = table.touch(start) else { return }
                cancelOthers()
                switch target {
                case .bare:
                    table.bare()
                case .object(let object):
                    held = Held(object: object, limit: table.lift(object), start: start, startInWindow: finger, finger: finger)
                    let link = CADisplayLink(target: self, selector: #selector(scrollAlong))
                    link.add(to: .main, forMode: .common)
                    self.link = link
                }
            case .changed:
                held?.finger = finger
                follow()
            case .ended, .cancelled, .failed:
                if hold.state == .ended { held?.finger = finger }
                follow()
                finish()
            default:
                break
            }
        }

        private func follow() {
            guard let held, let now = point(held.finger) else { return }
            table.drag.translation = held.limit(CGSize(width: now.x - held.start.x, height: now.y - held.start.y))
        }

        private func finish() {
            link?.invalidate()
            link = nil
            guard let held else { return }
            self.held = nil
            table.drop(held.object, table.drag.translation)
        }

        /// Scrolls the table while the object is held near its top or bottom edge.
        @objc private func scrollAlong(_ link: CADisplayLink) {
            guard let held, let view = table.probe.view, view.window != nil else { return finish() }
            // Holding something that already lies near an edge doesn't scroll until it is dragged.
            guard hypot(held.finger.x - held.startInWindow.x, held.finger.y - held.startInWindow.y) > 12 else { return }
            var above = view.superview
            while let next = above, !(next is UIScrollView) { above = next.superview }
            guard let scroll = above as? UIScrollView else { return }
            let insets = scroll.adjustedContentInset
            let shown = scroll.convert(scroll.bounds, to: nil).inset(by: insets)
            let speed = SpellTable.scrollSpeed(finger: held.finger.y, top: shown.minY, bottom: shown.maxY)
            guard speed != 0 else { return }
            let top = -insets.top
            let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + insets.bottom)
            let y = min(bottom, max(top, scroll.contentOffset.y + speed * (link.targetTimestamp - link.timestamp)))
            guard y != scroll.contentOffset.y else { return }
            scroll.contentOffset.y = y
            follow()
        }
    }
}

/// Moves the lifted object with the finger.
struct TableCarried: ViewModifier {
    let drag: TableDrag
    let lifted: Bool

    func body(content: Content) -> some View {
        content.offset(lifted ? drag.translation : .zero)
    }
}

/// The slight rocking of everything while the table is edited. It is one repeating animation that the
/// system runs; nothing is worked out or drawn again while things rock.
struct TableRocking: ViewModifier {
    let rocks: Bool
    /// Bigger things turn less, so their corners move about as far as small ones'.
    let size: CGSize
    /// Keeps neighbors out of step.
    let index: Int

    /// From one side to the other, 0 to 1.
    @State private var swing: Double = 0

    func body(content: Content) -> some View {
        let angle = min(2.4, 320 / max(1, max(size.width, size.height))) * (index.isMultiple(of: 2) ? 1 : -1)
        content
            .rotationEffect(.degrees(swing * angle))
            .rotationEffect(.degrees(rocks ? -angle / 2 : 0))
            .onChange(of: rocks, initial: true) {
                let duration = 0.13 + 0.012 * Double(index % 3)
                withAnimation(rocks ? .easeInOut(duration: duration).repeatForever(autoreverses: true) : .easeOut(duration: 0.2)) {
                    swing = rocks ? 1 : 0
                }
            }
    }
}

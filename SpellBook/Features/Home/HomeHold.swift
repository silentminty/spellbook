import SwiftUI
import UIKit

// Picking things up on Home, in both layouts: the touch and hold, the drag that follows it, and how things
// look meanwhile. The rules are in `Derive/TableMoves.swift`, `Derive/SpellBento.swift` and `Derive/PadBento.swift`.

/// What a hold takes hold of in a layout of tiles.
nonisolated struct HomeTileTouch<Item> {
    let item: Item
    /// Where the finger is, and where the tile is, in the layout's points.
    let point: CGPoint
    let frame: CGRect
}

/// A tile under the finger while Home is edited.
nonisolated struct HomeLift<Item: Sendable>: Sendable {
    let item: Item
    /// Where the finger took it, in the layout's points.
    let start: CGPoint
    /// The same place as a fraction of the tile, so the finger stays on it if the tile changes shape.
    let grab: UnitPoint
    /// The order when it was lifted.
    let order: [Item]

    init(_ touch: HomeTileTouch<Item>, order: [Item]) {
        item = touch.item
        start = touch.point
        grab = UnitPoint(
            x: (touch.point.x - touch.frame.minX) / max(1, touch.frame.width),
            y: (touch.point.y - touch.frame.minY) / max(1, touch.frame.height))
        self.order = order
    }

    /// Where the tile lies at the size it has now, before the drag moves it.
    func origin(of size: CGSize) -> CGPoint {
        CGPoint(x: start.x - grab.x * size.width, y: start.y - grab.y * size.height)
    }
}

/// The deeper shadow under a tile that is in the hand.
struct HomeLiftShadow<Outline: Shape>: View {
    let shape: Outline

    var body: some View {
        shape.fill(.black.opacity(0.35)).shadow(color: .black.opacity(0.6), radius: 22, y: 16)
    }
}

/// How far the lifted thing has been dragged. Only that one reads it, so nothing else on Home
/// updates while the finger moves.
@Observable final class HomeDrag {
    var translation: CGSize = .zero
}

/// A view behind what is picked up, inside the scroll view, to read touches in its points and to scroll along.
final class HomeProbe {
    weak var view: UIView?
}

struct HomeProbeView: UIViewRepresentable {
    let probe: HomeProbe

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        probe.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}

/// One touch and hold for a whole layout. What it takes hold of is decided once, when it begins, so a
/// hold on a thing never also counts as a hold on what is under it. Taps, sideways swipes and scrolling are
/// left to their own gestures: they have all moved or lifted before the hold is long enough.
struct HomeHoldGesture<Item>: UIGestureRecognizerRepresentable {
    var duration: TimeInterval = 0.33
    let probe: HomeProbe
    let drag: HomeDrag
    /// A board that fits in the window never needs a display link at its edges.
    var scrolls = true
    /// How much of the screen's bottom is covered: a drag scrolls the page just above that.
    var bottomCover: () -> CGFloat = { 0 }
    /// What a hold at a point (in the probe's points) takes hold of; nil for nothing.
    let touch: (CGPoint) -> Item?
    /// Takes hold, and says how far a drag may take it. Nil when there is nothing to drag.
    let lift: (Item) -> ((CGSize) -> CGSize)?
    /// The finger is at this point while something is held.
    var moved: (Item, CGPoint) -> Void = { _, _ in }
    /// It was let go that far from where it was lifted.
    let drop: (Item, CGSize) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(self) }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = duration
        hold.delegate = context.coordinator
        return hold
    }

    func updateUIGestureRecognizer(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.home = self
        if hold.state == .possible { hold.minimumPressDuration = duration }
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.home = self
        context.coordinator.handle(hold)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var home: HomeHoldGesture

        /// Something in the hand.
        private struct Held {
            let item: Item
            let limit: (CGSize) -> CGSize
            /// Where it was taken, in the probe's points and in the window.
            let start, startInWindow: CGPoint
            /// Where the finger is, in the window.
            var finger: CGPoint
        }

        private var held: Held?
        private var link: CADisplayLink?
        /// The gestures this touch also has going.
        private let others = NSHashTable<UIGestureRecognizer>.weakObjects()

        init(_ home: HomeHoldGesture) { self.home = home }

        // Always by way of the probe's own window: `nil` there means the screen held upright, which
        // is somewhere else entirely once the window is rotated.
        private var window: UIWindow? { home.probe.view?.window }

        private func point(_ inWindow: CGPoint) -> CGPoint? {
            window.flatMap { home.probe.view?.convert(inWindow, from: $0) }
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            others.removeAllObjects()
            return true
        }

        // SwiftUI's own gestures (a button, a tap) begin as soon as the finger is down, so the
        // hold has to run alongside them, and cancels them when it takes. Never alongside a pan: a finger
        // that scrolls the page or swipes a photo isn't holding.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            guard !(other is UIPanGestureRecognizer), !(other.view is UIScrollView), !(other.view is UIWindow) else {
                return false
            }
            others.add(other)
            return true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            point(recognizer.location(in: window)).flatMap(home.touch) != nil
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
            let finger = hold.location(in: window)
            switch hold.state {
            case .began:
                guard let start = point(finger), let item = home.touch(start) else { return }
                cancelOthers()
                guard let limit = home.lift(item) else { return }
                held = Held(item: item, limit: limit, start: start, startInWindow: finger, finger: finger)
                guard home.scrolls else { return }
                let link = CADisplayLink(target: self, selector: #selector(scrollAlong))
                link.add(to: .main, forMode: .common)
                self.link = link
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
            home.drag.translation = held.limit(CGSize(width: now.x - held.start.x, height: now.y - held.start.y))
            home.moved(held.item, now)
        }

        private func finish() {
            link?.invalidate()
            link = nil
            guard let held else { return }
            self.held = nil
            home.drop(held.item, home.drag.translation)
        }

        /// Scrolls the page while what is held is near its top or bottom edge.
        @objc private func scrollAlong(_ link: CADisplayLink) {
            guard let held, let view = home.probe.view, view.window != nil else { return finish() }
            // Holding something that already lies near an edge doesn't scroll until it is dragged.
            guard hypot(held.finger.x - held.startInWindow.x, held.finger.y - held.startInWindow.y) > 12 else { return }
            var above = view.superview
            while let next = above, !(next is UIScrollView) { above = next.superview }
            guard let scroll = above as? UIScrollView else { return }
            let insets = scroll.adjustedContentInset
            let shown = scroll.convert(scroll.bounds, to: view.window).inset(by: insets)
            let speed = SpellTable.scrollSpeed(
                finger: held.finger.y, top: shown.minY,
                bottom: shown.maxY - home.bottomCover())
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

/// Moves the lifted thing with the finger.
struct HomeCarried: ViewModifier {
    let drag: HomeDrag
    let lifted: Bool

    func body(content: Content) -> some View {
        content.offset(lifted ? drag.translation : .zero)
    }
}

/// The slight rocking of everything while Home is edited. It is one repeating animation that the
/// system runs; nothing is worked out or drawn again while things rock.
struct HomeRocking: ViewModifier {
    let rocks: Bool
    /// From one side to the other.
    let degrees: Double
    /// Keeps neighbors out of step.
    let index: Int

    /// From one side to the other, 0 to 1.
    @State private var swing: Double = 0

    func body(content: Content) -> some View {
        let angle = degrees * (index.isMultiple(of: 2) ? 1 : -1)
        content
            .rotationEffect(.degrees(swing * angle))
            .rotationEffect(.degrees(rocks ? -angle / 2 : 0))
            .onChange(of: rocks, initial: true) {
                let duration = 0.13 + 0.012 * Double(index % 3)
                withAnimation(
                    rocks ? .easeInOut(duration: duration).repeatForever(autoreverses: true) : .easeOut(duration: 0.2)
                ) {
                    swing = rocks ? 1 : 0
                }
            }
    }
}

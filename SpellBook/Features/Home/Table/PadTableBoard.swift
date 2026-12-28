import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The full window is the coordinate space for both input and drawing. Controls are siblings above it.
struct PadTableBoard<Content: View>: View {
    let pad: PadTable
    let layout: SpellTable.Layout
    let light: TableLight
    let pointer: PadLamp
    let active: Bool
    let probe: HomeProbe
    /// The spells are on the table.
    let ready: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .frame(width: pad.size.width, height: pad.size.height)
            .clipped()
            .gesture(
                LampDrag(
                    layout: layout, light: light, pointer: pointer, reduceMotion: reduceMotion, active: active,
                    probe: probe)
            )
            .onContinuousHover { phase in
                pointer.hover(phase, layout: layout, light: light, reduceMotion: reduceMotion)
            }
            .background(PadWelcomeWatch())
            .onAppear {
                pointer.update(layout, active: active, light: light)
                welcome()
            }
            .onChange(of: layout) {
                pointer.update(layout, active: active, light: light)
                welcome()
            }
            .onChange(of: ready) { welcome() }
            .onChange(of: reduceMotion) { welcome() }
            .onChange(of: active) {
                if !active { covered() }
                pointer.update(layout, active: active, light: light)
                welcome()
            }
            .onChange(of: scenePhase) { if scenePhase == .background { PadWelcome.shared.end(.leftApp) } }
            .onDisappear {
                if PadWelcome.shared.isGoing { PadWelcome.shared.end(.page) } else { PadWelcome.shared.pause() }
                pointer.update(layout, active: false, light: light)
            }
    }

    private func welcome() {
        guard active, ready else { return PadWelcome.shared.pause() }
        PadWelcome.shared.table(layout, light: light, lamp: pointer, reduceMotion: reduceMotion)
    }

    /// Something covers the table, or it is being edited, which ends the welcome round. A table that only stops
    /// for a moment, before the round has set off, waits again.
    private func covered() {
        if scenePhase == .active {
            PadWelcome.shared.end(.page)
        } else if PadWelcome.shared.isGoing {
            PadWelcome.shared.end(.leftApp)
        }
    }
}

/// Track a finger from contact, but recognize only after it moves. A stationary finger is still
/// a tap or a hold. Once a hold wins, UIKit fails the drag and gives the finger to HomeHoldGesture.
private struct LampDrag: UIGestureRecognizerRepresentable {
    let layout: SpellTable.Layout
    let light: TableLight
    let pointer: PadLamp
    let reduceMotion: Bool
    let active: Bool
    let probe: HomeProbe

    func makeUIGestureRecognizer(context: Context) -> Finger {
        let finger = Finger()
        finger.input = self
        finger.isEnabled = active
        finger.delegate = finger
        return finger
    }

    func updateUIGestureRecognizer(_ finger: Finger, context: Context) {
        finger.input = self
        if finger.isEnabled != active { finger.isEnabled = active }
    }

    /// Touch phases are handled directly, including down and up while still possible.
    func handleUIGestureRecognizerAction(_ finger: Finger, context: Context) {}

    /// A tap fails this recognizer after release so the underlying control can finish.
    final class Finger: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var input: LampDrag?
        private var start: CGPoint?
        /// Where the finger is, until the lamp has been told that it lifted.
        private var last: CGPoint?
        private var pile = false
        /// The gestures this touch also has going.
        private let others = NSHashTable<UIGestureRecognizer>.weakObjects()

        /// Taps and the pile's pan wait for direction. A long press can win while this is still possible.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UITapGestureRecognizer || other is UIPanGestureRecognizer
        }

        /// SwiftUI's buttons and taps begin as soon as the finger is down, and would keep the lamp from following it.
        /// So this runs beside them and the hold, and ends them once the finger drags.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            guard !(other is UIPanGestureRecognizer), !(other.view is UIWindow) else { return false }
            others.add(other)
            return true
        }

        /// So a drag that started on an object doesn't open it.
        private func cancelOthers() {
            for other in others.allObjects {
                other.isEnabled = false
                other.isEnabled = true
            }
            others.removeAllObjects()
        }

        /// The lamp comes to rest where the finger was, however the touch ended.
        private func letGo() {
            guard let point = last, let input else { return }
            last = nil
            // Without the light, the board looks for the lamp's object itself (`PadLamp.update`).
            guard input.active else { return }
            input.pointer.release(point, layout: input.layout, light: input.light, reduceMotion: input.reduceMotion)
        }

        private func point(_ touch: UITouch) -> CGPoint {
            touch.location(in: input?.probe.view ?? view)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            // The first finger has the lamp.
            for touch in touches where start != nil || touch != touches.first { ignore(touch, for: event) }
            guard start == nil, let touch = touches.first, let input else { return }
            let point = point(touch)
            start = point
            last = point
            pile =
                SpellTable.touch(at: point, places: input.layout.places, lit: input.light.awake ?? .today)
                == .object(.today)
            input.pointer.down(point, layout: input.layout, light: input.light, reduceMotion: input.reduceMotion)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first, let start, let input else { return }
            let point = point(touch)
            last = point
            if state == .possible {
                let delta = CGSize(width: point.x - start.x, height: point.y - start.y)
                guard hypot(delta.width, delta.height) >= 8 else { return }
                if pile && PadTable.pileSwipe(delta) {
                    last = nil
                    input.pointer.rest(
                        on: .today, layout: input.layout, light: input.light, reduceMotion: input.reduceMotion)
                    state = .failed
                    return
                }
                cancelOthers()
                state = .began
            } else {
                state = .changed
            }
            input.pointer.drag(point, layout: input.layout, light: input.light)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { last = point(touch) }
            letGo()
            state = state == .possible ? .failed : .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            letGo()
            state = state == .possible ? .failed : .cancelled
        }

        override func reset() {
            super.reset()
            // A hold that took the finger ends this without a last touch.
            letGo()
            start = nil
            others.removeAllObjects()
            pile = false
        }
    }
}

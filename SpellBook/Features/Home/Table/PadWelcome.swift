import SwiftUI
import UIKit

/// Runs `WelcomeRound` on the iPad's table. It is the app's, not a view's: the round happens once each time the
/// app is launched.
@MainActor final class PadWelcome {
    static let shared = PadWelcome()

    private var round = WelcomeRound()
    /// The wait before the round, or the round itself. Nil afterwards.
    private var task: Task<Void, Never>?
    /// The table as it lies now, so objects are visited where they are.
    private var layout: SpellTable.Layout?
    private weak var lamp: PadLamp?
    private weak var watcher: UIView?
    private var recognizers: [UIGestureRecognizer] = []

    /// The table is on screen with its spells, or has just changed. While waiting, the stillness starts again.
    func table(_ layout: SpellTable.Layout, light: TableLight, lamp: PadLamp, reduceMotion: Bool) {
        self.layout = layout
        self.lamp = lamp
        if reduceMotion || UIAccessibility.isVoiceOverRunning { return end(.noMotion) }
        guard round.phase == .waiting else { return }
        task?.cancel()
        task = Task { [weak self] in
            guard (try? await Task.sleep(for: WelcomeRound.stillness)) != nil, let self else { return }
            if UIAccessibility.isVoiceOverRunning { return self.end(.noMotion) }
            guard let present = self.layout?.places.map(\.object), self.round.start() else { return }
            for object in WelcomeRound.stops(present) {
                guard !Task.isCancelled else { return }
                guard let layout = self.layout, layout.place(of: object) != nil else { continue }
                self.lamp?.visit(object, layout: layout, light: light)
                // It rests on the last one, so there is nothing to wait for there.
                if object != .today, (try? await Task.sleep(for: WelcomeRound.stop)) == nil { return }
            }
            self.round.finish()
            self.stop()
        }
    }

    /// The table isn't in front for a moment. A round that hasn't set off waits again later.
    func pause() {
        guard round.phase == .waiting else { return }
        task?.cancel()
        task = nil
    }

    var isGoing: Bool { round.phase == .going }

    func end(_ end: WelcomeRound.End) {
        if let left = round.end(end) { lamp?.leave(on: left) }
        stop()
    }

    private func stop() {
        task?.cancel()
        task = nil
        for recognizer in recognizers { recognizer.view?.removeGestureRecognizer(recognizer) }
        recognizers = []
    }

    // MARK: Touches, pointer and keys

    /// Watches the whole window, header and Search button too, until the round is over. It takes nothing away from
    /// what is under the finger.
    fileprivate func watch(_ view: UIView) {
        guard round.phase != .over, let window = view.window, watcher !== view else { return }
        for recognizer in recognizers { recognizer.view?.removeGestureRecognizer(recognizer) }
        watcher = view
        let input = InputWatcher()
        input.seen = { [weak self] end in self?.end(end) }
        let hover = UIHoverGestureRecognizer(target: input, action: #selector(InputWatcher.hovered(_:)))
        input.hover = hover
        recognizers = [input, hover]
        for recognizer in recognizers {
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = input
            window.addGestureRecognizer(recognizer)
        }
    }

    private final class InputWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var seen: ((WelcomeRound.End) -> Void)?
        weak var hover: UIHoverGestureRecognizer?

        /// A pointer that lies still sends no changes.
        @objc func hovered(_ recognizer: UIHoverGestureRecognizer) {
            if recognizer.state == .changed { seen?(.pointer) }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            seen?(.touch)
            state = .failed
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            seen?(.key)
            state = .failed
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

/// Gives the round the window to watch.
struct PadWelcomeWatch: UIViewRepresentable {
    func makeUIView(context: Context) -> WatchView { WatchView() }
    func updateUIView(_ view: WatchView, context: Context) {}

    final class WatchView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            PadWelcome.shared.watch(self)
        }
    }
}

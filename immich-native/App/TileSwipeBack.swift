import SwiftUI
import UIKit

/// On a page that leaves in its own way, such as back into its Home tile or out of Search, the swipe from the edge
/// does what the back button does. The system's own swipe would slide the page away instead.
struct TileSwipeBack: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> TileSwipeBackView { TileSwipeBackView(action: action) }
    func updateUIView(_ view: TileSwipeBackView, context: Context) { view.action = action }
    static func dismantleUIView(_ view: TileSwipeBackView, coordinator: ()) { view.release() }
}

final class TileSwipeBackView: UIView, UIGestureRecognizerDelegate {
    var action: () -> Void
    private let swipe = UIScreenEdgePanGestureRecognizer()
    private weak var stack: UINavigationController?

    init(action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        swipe.addTarget(self, action: #selector(swiped))
        swipe.delegate = self
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return release() }
        let responders = sequence(first: self as UIResponder, next: \.next)
        guard let found = responders.lazy.compactMap({ $0 as? UINavigationController }).first, found !== stack
        else { return }
        release()
        stack = found
        swipe.edges = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        found.view.addGestureRecognizer(swipe)
        // It would slide the page away from anywhere on it.
        found.interactiveContentPopGestureRecognizer?.isEnabled = false
    }

    func release() {
        guard let stack else { return }
        stack.view.removeGestureRecognizer(swipe)
        // The page that comes next may have a swipe of its own already.
        let others = stack.view.gestureRecognizers ?? []
        if !others.contains(where: { $0.delegate is TileSwipeBackView }) {
            stack.interactiveContentPopGestureRecognizer?.isEnabled = true
        }
        self.stack = nil
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        stack?.transitionCoordinator == nil && stack?.presentedViewController == nil
    }

    /// What is under the finger waits, and so does the system's swipe.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool
    { true }

    @objc private func swiped() {
        if swipe.state == .began { action() }
    }
}

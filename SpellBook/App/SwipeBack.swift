import UIKit

/// Keeps the system swipe-from-the-left-edge back gesture on pages that hide the navigation bar.
///
/// Most pushed pages draw their own chrome and hide the bar (`.toolbar(.hidden, for: .navigationBar)`).
/// UIKit's default delegate for the edge-pan then refuses to start, so a hidden bar would also mean no
/// swipe back. This delegate lets it start whenever there is a page to go back to.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        // Not on the root page, and not while a push or pop is still animating.
        return viewControllers.count > 1 && transitionCoordinator == nil
    }
}

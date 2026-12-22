import Testing
import UIKit
@testable import immich_native

@MainActor
struct SwipeBackTests {
    @Test func edgeSwipeStartsOnlyWhenThereIsAPageToGoBackTo() throws {
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.loadViewIfNeeded()
        let edge = try #require(nav.interactivePopGestureRecognizer)
        #expect(edge.delegate === nav)
        #expect(!nav.gestureRecognizerShouldBegin(edge))

        nav.setViewControllers([UIViewController(), UIViewController()], animated: false)
        #expect(nav.gestureRecognizerShouldBegin(edge))
    }

    @Test func otherGesturesAreLeftAlone() {
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.loadViewIfNeeded()
        #expect(nav.gestureRecognizerShouldBegin(UIPanGestureRecognizer()))
    }
}

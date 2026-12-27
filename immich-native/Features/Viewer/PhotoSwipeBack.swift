import SwiftUI
import UIKit

/// On a spell's page or All photos, opened from a photo, the swipe from the edge pulls the page away from a picture of the
/// photo page, and then the photo page is there. The system's own swipe would show the page underneath instead.
struct PhotoSwipeBack: View {
    let route: Route
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOn: Bool {
        guard !inSearchStack, let stackSection else { return false }
        let path = router.paths[stackSection, default: []]
        return path.last == route && router.leadsToPhoto(from: path, in: stackSection)
    }

    /// On a page with steps of its own the swipe takes those first. False when there is none left.
    private func stepsBack() -> Bool {
        guard case .similar(let page) = route else { return false }
        return withAnimation(reduceMotion ? Motion.fade : Motion.spring) { page.stepBack() }
    }

    var body: some View {
        if isOn {
            EdgeSwipe(
                router: router, actions: session.actions, reduceMotion: reduceMotion, stepsBack: stepsBack
            )
            .accessibilityHidden(true)
        }
    }
}

private struct EdgeSwipe: UIViewRepresentable {
    let router: Router
    let actions: AssetActions
    let reduceMotion: Bool
    let stepsBack: () -> Bool

    func makeUIView(context: Context) -> EdgeSwipeView {
        EdgeSwipeView(router: router, actions: actions, stepsBack: stepsBack)
    }
    func updateUIView(_ view: EdgeSwipeView, context: Context) { view.reduceMotion = reduceMotion }
    static func dismantleUIView(_ view: EdgeSwipeView, coordinator: ()) { view.release() }
}

private final class EdgeSwipeView: UIView, UIGestureRecognizerDelegate {
    var reduceMotion = false
    private let router: Router
    private let actions: AssetActions
    private let stepsBack: () -> Bool
    private let swipe = UIScreenEdgePanGestureRecognizer()
    private weak var stack: UINavigationController?
    private var pull: Pull?

    private struct Pull {
        let passage: SpellPassage
        let photo: UIView
        let shade: UIView
    }

    init(router: Router, actions: AssetActions, stepsBack: @escaping () -> Bool) {
        self.router = router
        self.actions = actions
        self.stepsBack = stepsBack
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        swipe.addTarget(self, action: #selector(swiped))
        swipe.delegate = self
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return release() }
        var responder: UIResponder? = self
        while let next = responder, !(next is UINavigationController) { responder = next.next }
        guard let found = responder as? UINavigationController, found !== stack else { return }
        release()
        stack = found
        swipe.edges = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        found.view.addGestureRecognizer(swipe)
        letSystemSwipe(false)
    }

    func release() {
        swipe.view?.removeGestureRecognizer(swipe)
        letSystemSwipe(true)
        stack = nil
    }

    private func letSystemSwipe(_ isOn: Bool) {
        stack?.interactivePopGestureRecognizer?.isEnabled = isOn
        stack?.interactiveContentPopGestureRecognizer?.isEnabled = isOn
    }

    /// As with the system's swipe, what is under the finger waits.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool
    { true }

    @objc private func swiped() {
        let width = max(1, stack?.view.bounds.width ?? 1)
        let direction: CGFloat = swipe.edges == .right ? -1 : 1
        let distance = max(0, swipe.translation(in: stack?.view).x * direction)
        switch swipe.state {
        case .began: begin()
        case .changed: follow(distance / width, direction: direction)
        case .ended:
            let speed = swipe.velocity(in: stack?.view).x * direction
            finish(goesBack: distance + speed * 0.2 > width / 2, direction: direction)
        case .cancelled, .failed: finish(goesBack: false, direction: direction)
        default: break
        }
    }

    private func begin() {
        guard pull == nil, !stepsBack(), let back = router.photoReturn else { return }
        // Without a picture that still shows the photo page, the page goes back into its button.
        guard let photo = back.picture, photo.bounds.size == SpellPassage.window?.bounds.size,
            let current = back.photo.current,
            !actions.removedIDs.contains(current.id), let passage = SpellPassage()
        else {
            // Ends this swipe; the page is on its way already.
            swipe.isEnabled = false
            return SpellPassage.backToPhoto(router, removed: actions.removedIDs, reduceMotion: reduceMotion)
        }
        let stage = passage.stage
        photo.frame = stage.bounds
        stage.insertSubview(photo, belowSubview: passage.picture)
        let shade = UIView(frame: stage.bounds)
        shade.backgroundColor = UIColor(white: 0, alpha: 0.3)
        stage.insertSubview(shade, belowSubview: passage.picture)
        pull = Pull(passage: passage, photo: photo, shade: shade)
        follow(0, direction: 1)
    }

    /// The photo page comes along a little, as a page underneath does.
    private func follow(_ progress: CGFloat, direction: CGFloat) {
        guard let pull else { return }
        let width = pull.photo.bounds.width
        pull.passage.picture.transform = CGAffineTransform(translationX: progress * width * direction, y: 0)
        pull.photo.transform = CGAffineTransform(translationX: (progress - 1) * width * 0.3 * direction, y: 0)
        pull.shade.alpha = 1 - progress
    }

    private func finish(goesBack: Bool, direction: CGFloat) {
        guard let pull else { return }
        self.pull = nil
        let router = router
        let removed = actions.removedIDs
        let passage = pull.passage
        let finishing = UIViewPropertyAnimator(duration: 0.3, dampingRatio: 1) {
            let width = pull.photo.bounds.width
            passage.picture.transform = goesBack ? CGAffineTransform(translationX: width * direction, y: 0) : .identity
            pull.photo.transform =
                goesBack ? .identity : CGAffineTransform(translationX: -width * 0.3 * direction, y: 0)
            pull.shade.alpha = goesBack ? 0 : 1
        }
        finishing.startAnimation()
        Task {
            if goesBack {
                _ = await finishing.addCompletion()
                // The pages change under the picture, which looks like the page that comes.
                router.returnToPhoto(without: removed)
                await SpellPassage.photoPageIsBack(router)
                await UIView.fade(pull.photo, duration: 0.15)
            } else {
                _ = await finishing.addCompletion()
            }
            pull.photo.removeFromSuperview()
            pull.photo.transform = .identity
            pull.photo.alpha = 1
            passage.picture.transform = .identity
            passage.end()
        }
    }
}

private extension ViewerRequest {
    var current: Asset? { photos[safe: index] }
}

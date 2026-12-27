import SwiftUI
import UIKit

/// The way from a photo page into a spell or All photos and back. A picture of the page that is left covers the app, in a window of its
/// own, while the pages change underneath at once. Then the spell's page grows out of the button that was tapped, or
/// shrinks back into it. With Reduce Motion the picture fades.
@MainActor final class SpellPassage {
    private static var current: SpellPassage?
    private static let duration = 0.5

    private let cover: UIWindow
    /// The picture of the page that is left. Its mask is the opening.
    let picture: UIView
    /// Holds what lies in the cover, for `PhotoSwipeBack`.
    var stage: UIView { cover.rootViewController?.view ?? cover }

    /// The window the app's pages are in.
    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    /// Nil when there is nothing to take a picture of, or while another passage is under way.
    init?() {
        guard Self.current == nil, let window = Self.window, let scene = window.windowScene,
            let picture = window.snapshotView(afterScreenUpdates: false)
        else { return nil }
        self.picture = picture
        cover = UIWindow(windowScene: scene)
        cover.frame = window.frame
        cover.windowLevel = .normal + 1
        cover.overrideUserInterfaceStyle = .dark
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.accessibilityElementsHidden = true
        cover.rootViewController = controller
        cover.isHidden = false
        picture.frame = controller.view.bounds
        controller.view.addSubview(picture)
        Self.current = self
    }

    // MARK: There and back

    /// Opens `pages` from the photo page, out of the button whose middle is at `button`; without one, the picture of the
    /// photo page fades.
    static func open(
        _ pages: [Route], from photo: ViewerRequest, button: CGPoint, router: Router, reduceMotion: Bool
    ) {
        guard let passage = SpellPassage() else { return router.openPages(pages, from: photo) }
        router.openPages(pages, from: photo, button: button, picture: passage.picture)
        Task {
            await pagesHaveChanged { window?.rootViewController?.presentedViewController == nil }
            await passage.leave(reduceMotion || button == .zero ? .fade : .openingAt(button))
        }
    }

    /// Opens All photos from the photo page when the photo can't fly there: the picture of the photo page just fades.
    static func openAllPhotos(at asset: Asset, from photo: ViewerRequest, button: CGPoint, router: Router) {
        guard let passage = SpellPassage() else { return router.openAllPhotos(at: asset, from: photo) }
        router.openAllPhotos(at: asset, from: photo, button: button, picture: passage.picture)
        Task {
            await pagesHaveChanged { window?.rootViewController?.presentedViewController == nil }
            await passage.leave(.fade)
        }
    }

    /// Back from the page in front to the photo it was opened from.
    static func backToPhoto(_ router: Router, removed: Set<String>, reduceMotion: Bool) {
        guard let back = router.photoReturn else { return }
        guard let passage = SpellPassage() else {
            router.returnToPhoto(without: removed)
            Task { await photoPageIsBack(router) }
            return
        }
        // A turned phone has the button somewhere else.
        let isSameWindow = passage.picture.bounds.contains(back.button) && back.button != .zero
        router.returnToPhoto(without: removed)
        Task {
            await photoPageIsBack(router)
            await passage.leave(
                reduceMotion || !isSameWindow || router.isPhotoPageClosed ? .fade : .closingAt(back.button))
        }
    }

    /// Returns when the photo page is there again, and search under it if it was opened from there.
    static func photoPageIsBack(_ router: Router) async {
        await pagesHaveChanged {
            var top = window?.rootViewController
            var covers = 0
            while let next = top?.presentedViewController {
                top = next
                covers += 1
            }
            guard top?.isBeingPresented != true else { return false }
            if router.showSearch, covers == 1 { router.openPhotoOverSearch() }
            return covers >= (router.showSearch ? 1 : 0) + (router.isPhotoPageClosed ? 0 : 1)
        }
        // However long search took, the photo page has to come.
        router.openPhotoOverSearch()
    }

    /// Waits until the new pages have been on screen for a few frames, so that they have drawn their photos. Not for long:
    /// the person is waiting.
    private static func pagesHaveChanged(_ isDone: () -> Bool) async {
        var frames = 0
        let limit = ContinuousClock.now + .seconds(0.8)
        while frames < 4, ContinuousClock.now < limit {
            try? await Task.sleep(for: .milliseconds(16))
            frames = isDone() ? frames + 1 : 0
        }
    }

    // MARK: The picture

    enum Leaving {
        case openingAt(CGPoint)
        case closingAt(CGPoint)
        case fade
    }

    func leave(_ way: Leaving) async {
        switch way {
        case .openingAt(let point): await animateMask(at: point, opens: true)
        case .closingAt(let point): await animateMask(at: point, opens: false)
        case .fade:
            await UIView.fade(picture, duration: 0.25)
        }
        end()
    }

    func end() {
        picture.layer.mask = nil
        picture.alpha = 1
        picture.removeFromSuperview()
        cover.isHidden = true
        if Self.current === self { Self.current = nil }
    }

    /// A round hole that grows until the picture is gone, or a round picture that shrinks until it is.
    private func animateMask(at point: CGPoint, opens: Bool) async {
        let bounds = picture.bounds
        let corners = [bounds.minX, bounds.maxX].flatMap { x in
            [bounds.minY, bounds.maxY].map { y in hypot(x - point.x, y - point.y) }
        }
        let reach = corners.max() ?? 0
        func path(_ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            if opens { path.addRect(bounds) }
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
            return path
        }
        let mask = CAShapeLayer()
        mask.fillRule = .evenOdd
        mask.path = path(opens ? reach : 0.01)
        picture.layer.mask = mask
        let growth = CABasicAnimation(keyPath: "path")
        growth.fromValue = path(opens ? 0.01 : reach)
        growth.duration = Self.duration
        growth.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        mask.add(growth, forKey: "path")
        try? await Task.sleep(for: .seconds(Self.duration))
    }
}

extension UIView {
    /// Fades `view` out and returns when it is gone.
    static func fade(_ view: UIView, duration: TimeInterval) async {
        await withCheckedContinuation { gone in
            UIView.animate(withDuration: duration) {
                view.alpha = 0
            } completion: { _ in
                gone.resume()
            }
        }
    }
}

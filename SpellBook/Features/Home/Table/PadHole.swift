import SwiftUI
import UIKit

/// The picture and the hole in it, over the window, while a page opens out of its object on iPad's Home (a charm
/// or a tile) or closes onto it. The pages change underneath without a slide, and don't know about it.
///
/// Whatever else happens meanwhile (another page, the Viewer, search, the app leaving the front, the window
/// changing size) takes the picture away at once.
@MainActor final class PadHole: NSObject {
    private static let opening = 0.45
    private static let closing = 0.3
    private static let fading = 0.2

    private weak var router: Router?
    /// A view as big as the layout in front, which says where that is in the window.
    private var probe: HomeProbe?
    /// The hole over an object of that layout, in that view's coordinates. Nil when the object isn't there.
    private var holeOver: ((TableObject) -> PadHoleShape?)?
    /// The object the page on Home's stack was opened from.
    private var held: (object: TableObject, route: Route)?

    private var stage: UIView?
    private let mask = CAShapeLayer()
    private var link: CADisplayLink?
    private var isClosing = false
    private var object = TableObject.today
    /// What Home's stack has to hold while the picture is up.
    private var expected: [Route] = []
    private var bounds = CGRect.zero
    private var shape: PadHoleShape?
    private var frames = 0
    private var asked: CFTimeInterval?
    private var began: CFTimeInterval?
    private var ticked: CFTimeInterval?

    init(router: Router) {
        self.router = router
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(drop), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    /// The layout in front says where it is and where its things are. The last one to say so counts. One that has
    /// gone since isn't in a window anymore, and so has no holes.
    func show(_ probe: HomeProbe, holeOver: @escaping (TableObject) -> PadHoleShape?) {
        self.probe = probe
        self.holeOver = holeOver
    }

    /// Whether back on the page in front closes onto an object.
    func holds(_ path: [Route]) -> Bool {
        TileMotion.isOn && held.map { path == [$0.route] } == true
    }

    /// Home's stack changed: a page that is gone, however it went, has no object to close onto.
    func homeChanged(_ path: [Route]) {
        if let held, path.first != held.route { self.held = nil }
    }

    /// Runs `push` and opens the page it pushed out of `object`. Without the animation, `push` alone.
    func open(_ object: TableObject, push: () -> Void) {
        drop()
        held = nil
        guard TileMotion.isOn, let router, router.paths[.home, default: []].isEmpty,
            let window = probe?.view?.window, let shape = shape(of: object, in: window),
            let picture = window.snapshotView(afterScreenUpdates: false)
        else { return push() }
        raise(picture, in: window)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, push)
        let path = router.paths[.home, default: []]
        guard path.count == 1, let route = path.first else { return drop() }
        held = (object, route)
        self.object = object
        isClosing = false
        expected = path
        self.shape = shape
        // With Reduce Motion the whole picture fades, without a hole.
        if !UIAccessibility.isReduceMotionEnabled { cut(shape) }
        run()
    }

    /// Takes the page on Home's stack off and closes it onto its object. False when it can't, and the page should
    /// leave as usual.
    func close() -> Bool {
        guard stage == nil, let router, let held, holds(router.paths[.home, default: []]),
            router.section == .home, router.viewer == nil, !router.showSearch,
            let window = probe?.view?.window ?? Self.window,
            let picture = window.rootViewController?.view.snapshotView(afterScreenUpdates: false)
        else { return false }
        raise(picture, in: window)
        self.held = nil
        object = held.object
        isClosing = true
        expected = []
        shape = nil
        cut(PadHoleShape(center: CGPoint(x: bounds.midX, y: bounds.midY), size: bounds.size, corner: 0, tilt: 0))
        router.swapPages(in: .home) { _ = $0.popLast() }
        run()
        return true
    }

    /// Takes the picture away at once.
    @objc func drop() {
        link?.invalidate()
        link = nil
        stage?.removeFromSuperview()
        stage = nil
    }

    /// The iPad's pages are gone: signed out, or the window is narrow now, where pages leave as on iPhone.
    func forget() {
        drop()
        held = nil
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.compactMap(\.keyWindow).first
    }

    private func raise(_ picture: UIView, in window: UIWindow) {
        let stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        picture.frame = stage.bounds
        stage.addSubview(picture)
        window.addSubview(stage)
        self.stage = stage
        bounds = window.bounds
    }

    private func run() {
        frames = 0
        asked = nil
        began = nil
        ticked = nil
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    /// Where the object is in the window now.
    private func shape(of object: TableObject, in window: UIWindow) -> PadHoleShape? {
        guard let view = probe?.view, view.window === window, var shape = holeOver?(object) else { return nil }
        shape.center = view.convert(shape.center, to: window)
        return shape
    }

    /// On the way in the picture of Home is left outside the hole; on the way back the picture of the page inside.
    private func cut(_ hole: PadHoleShape) {
        guard let stage else { return }
        if isClosing {
            mask.path = hole.path
        } else {
            let path = CGMutablePath()
            path.addRect(stage.bounds)
            path.addPath(hole.path)
            mask.path = path
        }
        mask.fillRule = .evenOdd
        stage.layer.mask = mask
    }

    @objc private func frame(_ link: CADisplayLink) {
        frames += 1
        guard let router, let stage, let window = stage.window, window.bounds == bounds,
            UIApplication.shared.applicationState == .active, router.section == .home, router.viewer == nil,
            !router.showSearch, router.paths[.home, default: []] == expected
        else { return drop() }
        let asked = asked ?? link.timestamp
        self.asked = asked
        // A late frame, with a page being built, holds the hole back instead of skipping part of the way.
        if let start = began, let ticked { began = start + max(0, link.timestamp - ticked - 1 / 30) }
        ticked = link.timestamp
        let fades = UIAccessibility.isReduceMotionEnabled

        if began == nil {
            // The page or Home under the picture draws first.
            guard frames >= 3 else { return }
            if isClosing && !fades {
                let now = shape(of: object, in: window)
                let settled = now != nil && now == shape
                shape = now
                // Wait for Home to lie still; if the object isn't there, the page fades out.
                if !settled && link.timestamp - asked < 0.4 { return }
            }
            began = link.timestamp
        }
        guard let began else { return }
        let gone = isClosing && shape == nil
        let duration = fades || gone ? Self.fading : isClosing ? Self.closing : Self.opening
        let t = min(1, (link.timestamp - began) / duration)
        if fades || gone {
            stage.alpha = 1 - t
        } else if let shape {
            let full = shape.covering(bounds)
            let eased = t * t * (3 - 2 * t)
            cut(isClosing ? full.moved(eased, to: shape) : shape.moved(eased, to: full))
        }
        if t >= 1 { finish() }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        guard let stage else { return }
        self.stage = nil
        stage.isUserInteractionEnabled = false
        // Over the object, the picture of the page gives way to the object itself.
        UIView.animate(withDuration: isClosing ? TileMotion.fade : 0) {
            stage.alpha = 0
        } completion: { _ in
            stage.removeFromSuperview()
        }
    }
}

extension EnvironmentValues {
    /// What a card's page opens out of: its tile on iPad's Bento. Nil everywhere else.
    @Entry var padHoleObject: TableObject?
}

extension Router {
    /// Runs `page`, which opens a page, out of `object` on iPad's Home. Without an object it only runs it.
    func open(outOf object: TableObject?, _ page: () -> Void) {
        if let object { hole.open(object, push: page) } else { page() }
    }

    /// iPad Home's opening and closing, made when Home first shows.
    var hole: PadHole {
        if let padHole { return padHole }
        let hole = PadHole(router: self)
        padHole = hole
        return hole
    }
}

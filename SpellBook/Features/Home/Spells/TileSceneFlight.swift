import SwiftUI
import UIKit

/// What travels between a Home tile and its page when it isn't one photo: the earth, a fan of chips, a map. A view as big
/// as the window.
@MainActor protocol TileScene: UIView {
    /// Draws it `spread` of the way from the tile (0) to the page (1). `tile` and `page` are where it is at either end,
    /// in the window's coordinates.
    func draw(_ spread: Double, tile: CGRect, page: CGRect)
}

/// The way between a Home tile and its page for a `TileScene`. Spec: `docs/spells/tile-flight.md`.
///
/// The scene is drawn in a layer over the window, first exactly over the one on the screen. That one then hides
/// (`Router.tileSceneAway`), the pages change underneath without a slide, and the scene moves to the other end.
@MainActor final class TileSceneFlight {
    private static let duration = TileMotion.duration
    /// How long a page may take to say where the scene goes, in seconds.
    private static let patience = 1.2

    private let router: Router
    private let spell: SpellID
    private let window: UIWindow
    private let stage: UIView
    private let scene: any TileScene
    /// The way in: the page's route. Nil on the way back.
    private let route: Route?
    private let tile: PhotoFlightAnchor
    private var page: PhotoFlightAnchor?
    /// Where it started, and where it goes. The end may still move a little.
    private let from: CGRect
    private var aim: CGRect?
    /// A picture of what is being left.
    private var old: UIView?

    private var link: CADisplayLink?
    private var frames = 0
    private var started: CFTimeInterval?
    private var began: CFTimeInterval?
    private var ticked: CFTimeInterval?
    private var steadyFrames = 0
    private var framesSinceLanding: Int?
    private var isOver = false

    private init(
        _ scene: any TileScene, of spell: SpellID, route: Route?, from: CGRect, tile: PhotoFlightAnchor,
        page: PhotoFlightAnchor?, router: Router, window: UIWindow
    ) {
        self.scene = scene
        self.spell = spell
        self.route = route
        self.from = from
        self.tile = tile
        self.page = page
        self.router = router
        self.window = window
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        scene.frame = stage.bounds
        stage.addSubview(scene)
    }

    private static func place(of anchor: PhotoFlightAnchor) -> (window: UIWindow, frame: CGRect)? {
        guard let view = anchor.view, let window = view.window, view.bounds.width > 1, view.bounds.height > 1
        else { return nil }
        let frame = view.convert(view.bounds, to: window)
        return YearsAgoFlight.isOnScreen(frame, in: window.bounds) ? (window, frame) : nil
    }

    // MARK: Starting

    /// `scene` leaves the tile while `route` is pushed on Home. False when it can't, and the page should open as usual.
    static func open(_ route: Route, of spell: SpellID, scene: any TileScene, from tile: SpellTile, router: Router)
        -> Bool
    {
        guard TileFlight.canFly(router), let (window, frame) = place(of: tile.anchor) else { return false }
        TileSceneFlight(
            scene, of: spell, route: route, from: frame, tile: tile.anchor, page: nil, router: router, window: window
        ).start()
        return true
    }

    /// `scene` goes back into the tile. False when it can't, and the page should leave as usual.
    static func close(
        _ spell: SpellID, scene: any TileScene, from page: PhotoFlightAnchor, to tile: SpellTile, router: Router
    ) -> Bool {
        guard TileFlight.canFly(router), let (window, frame) = place(of: page) else { return false }
        TileSceneFlight(
            scene, of: spell, route: nil, from: frame, tile: tile.anchor, page: page, router: router, window: window
        ).start()
        return true
    }

    /// The page is there and says at `anchor` where the scene goes.
    func arrive(at anchor: PhotoFlightAnchor) {
        guard route != nil, page == nil else { return }
        page = anchor
    }

    private func start() {
        draw(0)
        window.addSubview(stage)
        router.tileSceneFlight = self
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    // MARK: Moving

    @objc private func frame(_ link: CADisplayLink) {
        frames += 1
        if let landed = framesSinceLanding {
            // The one underneath is drawn again before this one goes.
            framesSinceLanding = landed + 1
            if landed >= 2 { finish() }
            return
        }
        if old == nil {
            // This one is on the screen by now: the other hides, and then the screen is pictured without it.
            if frames == 1 { router.tileSceneAway = spell }
            guard frames > 3 else { return }
            return changePages()
        }
        // Something else took the page away meanwhile.
        if let route, router.paths[.home]?.last != route { return finish() }
        let start = started ?? link.timestamp
        started = start
        // A late frame, with a page being built, holds the flight back instead of skipping part of it.
        if let start = began, let ticked { began = start + max(0, link.timestamp - ticked - 1 / 30) }
        ticked = link.timestamp
        let end = (route == nil ? tile : page).flatMap(Self.place(of:))
        guard let began else { return seek(end?.frame, now: link.timestamp, waited: link.timestamp - start) }

        let t = min(1, (link.timestamp - began) / Self.duration)
        if let end = end?.frame { aim = t < 1 ? aim.map { TileFlightPlace.mix($0, end, 0.25) } ?? end : end }
        draw(t)
        if t >= 1 {
            router.tileSceneAway = nil
            framesSinceLanding = 0
        }
    }

    private func changePages() {
        let picture = window.rootViewController?.view.snapshotView(afterScreenUpdates: false)
        if let picture { stage.insertSubview(picture, at: 0) }
        old = picture
        let route = route
        router.swapPages(in: .home) { path in
            if let route { path.append(route) } else { _ = path.popLast() }
        }
        if picture == nil { finish() }
    }

    /// Waits for the other end to be on screen and to stand still.
    private func seek(_ end: CGRect?, now: CFTimeInterval, waited: Double) {
        guard let end else {
            steadyFrames = 0
            if waited > (route == nil ? 0.5 : Self.patience) { finish() }
            return
        }
        steadyFrames = end == aim ? steadyFrames + 1 : 0
        aim = end
        if steadyFrames >= 2 { began = now }
    }

    /// Everything as it is `t` of the way.
    private func draw(_ t: Double) {
        let eased = TileFlightPlace.eased(t), end = aim ?? from
        if route == nil {
            scene.draw(1 - eased, tile: end, page: from)
        } else {
            scene.draw(eased, tile: from, page: end)
        }
        old?.alpha = max(0, 1 - 1.8 * eased)
    }

    /// Ends it, wherever it is.
    private func finish() {
        guard !isOver else { return }
        isOver = true
        link?.invalidate()
        link = nil
        stage.isUserInteractionEnabled = false
        router.tileSceneAway = nil
        router.tileSceneFlight = nil
        UIView.animate(withDuration: TileMotion.fade) {
            self.stage.alpha = 0
        } completion: { _ in
            self.stage.removeFromSuperview()
        }
    }
}

extension Router {
    /// Opens `route` on Home's stack with what the tile draws, or with an ordinary push. `scene` is only made when it can
    /// travel.
    func open(_ route: Route, of spell: SpellID, from tile: SpellTile?, scene: () -> (any TileScene)?) {
        if let tile, TileFlight.canFly(self), let scene = scene(),
            TileSceneFlight.open(route, of: spell, scene: scene, from: tile, router: self)
        {
            return
        }
        push(route, in: .home)
    }

    /// Back from a spell's page to Home: what it draws returns into the tile when both are there, otherwise the page
    /// leaves as usual.
    func leave(
        _ spell: SpellID, from anchor: PhotoFlightAnchor, reduceMotion: Bool, scene: (SpellTile) -> (any TileScene)?
    ) {
        // Leaving already.
        guard tileFlight == nil, tileSceneFlight == nil else { return }
        if paths[.home]?.count == 1, TileFlight.canFly(self), let tile = tile(of: spell), let scene = scene(tile),
            TileSceneFlight.close(spell, scene: scene, from: anchor, to: tile, router: self)
        {
            return
        }
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { pop(in: .home) }
    }
}

/// How far a `TileSceneHost` is.
@Observable final class TileSceneState {
    fileprivate(set) var spread = 0.0
    fileprivate(set) var tile = CGRect.zero
    fileprivate(set) var page = CGRect.zero
}

/// A `TileScene` drawn by SwiftUI.
final class TileSceneHost<Content: View>: UIView, TileScene {
    private struct Root: View {
        let state: TileSceneState
        let content: (Double, CGRect, CGRect) -> Content

        var body: some View {
            content(state.spread, state.tile, state.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.colorScheme, .dark)
        }
    }

    private let state = TileSceneState()
    private let host: UIHostingController<Root>

    init(@ViewBuilder content: @escaping (Double, CGRect, CGRect) -> Content) {
        host = UIHostingController(rootView: Root(state: state, content: content))
        super.init(frame: .zero)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(host.view)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    func draw(_ spread: Double, tile: CGRect, page: CGRect) {
        state.spread = spread
        state.tile = tile
        state.page = page
    }
}

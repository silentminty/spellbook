import UIKit

/// The way between All places and standing inside a photo. The ring on the shelf grows until you are in it, or the
/// photo around you shrinks into its ring, in one movement of the real scene.
///
/// The view with the photo travels in a layer over the window while the pages change underneath without a slide.
@MainActor final class WideWorldJourney {
    /// How the photo looks where the journey starts: 0 at the ring, 1 inside.
    struct Look {
        var progress: Double
        var yaw: Double
        var pitch = 0.0
        var zoom = 1.0
    }

    /// Where the journey leads: a ring in the window's coordinates, and how it is turned.
    struct Landing {
        var ring: WideWorldCamera.Ring
        var yaw: Double
    }

    /// The Home tile as one end of the journey, in place of the inside: the scene is seen from the middle through the
    /// tile's opening, which looks almost as the flat photo there.
    struct Tile {
        /// The tile in the window; nil while it isn't there.
        let opening: () -> CGRect?
        let corner: CGFloat
        /// How large the photo is on the tile.
        let pointsPerRadian: Double
        /// What is in the middle of the tile, in degrees. The tile may go on turning.
        let yaw: () -> Double
        /// The tile's shade and words.
        let words: UIView?
    }

    let assetID: String?
    /// Whether it leads to the shelf, which has to say where (`land`).
    let isOut: Bool

    private let view: WideWorldPlaceView
    private let stage: UIView
    private let night = UIView()
    private let start: Look
    private var ring: WideWorldCamera.Ring
    /// Nil stays inside.
    private var landing: (() -> Landing?)?
    private var arrived: () -> Void = {}
    private let ended: () -> Void

    private var link: CADisplayLink?
    private var began: CFTimeInterval?
    private var duration = WideWorldFlight.duration
    private var patience: Task<Void, Never>?
    private var isOver = false
    /// While the scene isn't ready at the start: how many frames it must have drawn, and how many more to wait at most.
    private var unseen: (drawn: Int, patience: Int)?
    private var oldPage: UIView?
    private let tile: Tile?
    /// What the scene is seen through, from the tile to the whole screen.
    private let clip = UIView()
    private var opening = CGRect.zero
    private var steadyFrames = 0
    private var waited = 0
    private var lastOpening: CGRect?

    private init(
        _ view: WideWorldPlaceView, look: Look, ring: WideWorldCamera.Ring, isOut: Bool, tile: Tile? = nil,
        in window: UIWindow,
        ended: @escaping () -> Void
    ) {
        self.tile = tile
        self.view = view
        self.ring = ring
        self.isOut = isOut
        self.ended = ended
        assetID = view.asset?.id
        start = look
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        night.frame = stage.bounds
        clip.frame = stage.bounds
        night.backgroundColor = UIColor(red: 6 / 255, green: 8 / 255, blue: 18 / 255, alpha: 1)
        if tile == nil { stage.addSubview(night) }
        // The old page fades: under the growing ring, or over the photo, which hasn't moved yet, with its buttons.
        let old = window.snapshotView(afterScreenUpdates: false)
        old?.frame = stage.bounds
        if let old, !isOut || tile != nil { stage.addSubview(old) }
        view.isHidden = false
        view.frame = stage.bounds
        if let tile {
            clip.clipsToBounds = true
            clip.layer.cornerCurve = .continuous
            opening = isOut ? tile.opening() ?? .zero : stage.bounds
            clip.addSubview(night)
            clip.addSubview(view)
            if let words = tile.words { clip.addSubview(words) }
            stage.addSubview(clip)
        } else {
            stage.addSubview(view)
        }
        if let old, isOut, tile == nil { stage.addSubview(old) }
        window.addSubview(stage)
        // Its scene has to have the new size before it is drawn.
        view.layoutIfNeeded()
        draw(0)
        if tile != nil {
            // The tile, or the page with this ring, is still on the screen. The scene takes over once it is drawn.
            clip.alpha = 0
            unseen = (view.drawnFrames + 2, 20)
            oldPage = old
        } else if isOut {
            UIView.animate(withDuration: 0.3, delay: 0.05, options: .curveEaseOut) { old?.alpha = 0 }
        } else {
            // The old page still shows this ring. It takes over once its scene has been drawn at the new size.
            view.alpha = 0
            unseen = (view.drawnFrames + 2, 12)
            oldPage = old
        }
    }

    /// From a ring at `ring` on the shelf to the inside.
    static func into(
        _ view: WideWorldPlaceView, yaw: Double, ring: WideWorldCamera.Ring, in window: UIWindow,
        ended: @escaping () -> Void
    ) -> WideWorldJourney {
        let journey = WideWorldJourney(
            view, look: Look(progress: 0, yaw: yaw), ring: ring, isOut: false, in: window, ended: ended)
        journey.run()
        return journey
    }

    /// From the page to the shelf, which calls `land` once it is in place. If it never does, the page just fades.
    static func out(_ view: WideWorldPlaceView, look: Look, in window: UIWindow, ended: @escaping () -> Void)
        -> WideWorldJourney
    {
        let journey = WideWorldJourney(
            view, look: look, ring: .page(window.bounds.size), isOut: true, in: window, ended: ended)
        journey.patience = Task { [weak journey] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            journey?.finish()
        }
        return journey
    }

    /// From the Home tile to its ring on the shelf, which calls `land` once it is in place.
    static func out(
        _ view: WideWorldPlaceView, of tile: Tile, in window: UIWindow, ended: @escaping () -> Void
    ) -> WideWorldJourney {
        let journey = WideWorldJourney(
            view, look: Look(progress: 1, yaw: tile.yaw()), ring: .page(window.bounds.size), isOut: true, tile: tile,
            in: window, ended: ended)
        journey.duration = 0.5
        journey.patience = Task { [weak journey] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            journey?.finish()
        }
        return journey
    }

    /// From a ring on the shelf into the Home tile. It waits for the tile to be on the screen.
    static func into(
        _ view: WideWorldPlaceView, from: Landing, tile: Tile, in window: UIWindow, ended: @escaping () -> Void
    ) -> WideWorldJourney {
        let journey = WideWorldJourney(
            view, look: Look(progress: 0, yaw: from.yaw), ring: from.ring, isOut: false, tile: tile, in: window,
            ended: ended)
        journey.duration = 0.4
        journey.run()
        return journey
    }

    /// `landing` is asked again for every frame; `arrived` is called when the ring there may show itself.
    func land(_ landing: @escaping () -> Landing?, arrived: @escaping () -> Void) {
        guard !isOver, self.landing == nil else { return arrived() }
        patience?.cancel()
        self.landing = landing
        self.arrived = arrived
        // From the ring on the page it is a shorter way.
        if start.progress < 0.5 { duration = 0.6 }
        run()
    }

    private func run() {
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func frame(_ link: CADisplayLink) {
        if let wait = unseen {
            guard view.drawnFrames >= wait.drawn || wait.patience == 0 else {
                unseen?.patience -= 1
                // Never quite the same, so that it is drawn.
                return draw(wait.patience.isMultiple(of: 2) ? 0 : 1e-6)
            }
            unseen = nil
            if tile != nil {
                UIView.animate(withDuration: 0.1) { self.clip.alpha = 1 }
                return
            }
            UIView.animate(withDuration: 0.08) { self.view.alpha = 1 }
            UIView.animate(withDuration: 0.16, delay: 0.04, options: .curveEaseOut) { [oldPage] in oldPage?.alpha = 0 }
        }
        if let tile, !isOut {
            // The tile has to be on the screen, and to stand still when the way back begins.
            let now = tile.opening()
            steadyFrames = now != nil && now == lastOpening ? steadyFrames + 1 : 0
            lastOpening = now
            waited += 1
            if began == nil, steadyFrames < 2 {
                if waited > 40 { finish() }
                return
            }
        }
        let since = began ?? link.timestamp
        began = since
        let t = min(1, (link.timestamp - since) / duration)
        draw(t * t * (3 - 2 * t))
        if t >= 1 { finish(landed: isOut) }
    }

    /// Everything as it is `t` of the way there.
    private func draw(_ t: Double) {
        var look = start
        var ring = ring
        if isOut {
            if let end = landing?() {
                look.yaw += SphereMath.wrapYaw(end.yaw - look.yaw) * t
                ring.radius += (end.ring.radius - ring.radius) * t
                ring.center.x += (end.ring.center.x - ring.center.x) * t
                ring.center.y += (end.ring.center.y - ring.center.y) * t
            }
            look.progress *= 1 - t
            if tile == nil { night.alpha = max(0, 1 - 1.6 * t) }
        } else {
            look.progress = t
            if let tile {
                look.yaw += SphereMath.wrapYaw(tile.yaw() - look.yaw) * t
            } else {
                look.yaw *= 1 - t
            }
        }
        if let tile { drawOpening(of: tile, spread: isOut ? t : 1 - t) }
        view.look(
            progress: look.progress, yaw: look.yaw, pitch: look.pitch, zoom: look.zoom,
            fov: tile.map { 2 * atan(stage.bounds.height / 2 / max(1, $0.pointsPerRadian)) * 180 / .pi },
            size: stage.bounds.size, ring: ring)
    }

    /// `spread`: 0 at the tile, 1 where the scene has the whole screen.
    private func drawOpening(of tile: Tile, spread: Double) {
        // On the way out the tile is gone with Home; it stays where it was.
        let small = isOut ? opening : lastOpening ?? opening
        let hole = TileFlightPlace.mix(small, stage.bounds, spread)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.frame = hole
        clip.layer.cornerRadius = tile.corner * (1 - spread)
        // The scene keeps its size: its middle moves from the middle of the tile to the middle of the screen.
        view.frame = CGRect(
            x: (hole.width - stage.bounds.width) / 2, y: (hole.height - stage.bounds.height) / 2,
            width: stage.bounds.width, height: stage.bounds.height)
        night.frame = view.frame
        night.alpha = min(1, max(0, 1.6 * (1 - spread)))
        if let words = tile.words {
            words.frame.origin = CGPoint(x: 0, y: hole.height - words.bounds.height)
            words.alpha = 1 - TileFlightPlace.part(spread, from: 0, to: 0.3)
        }
        CATransaction.commit()
        oldPage?.alpha = max(0, 1 - 1.8 * (isOut ? spread : 1 - spread))
    }

    /// Ends it at once, wherever it is. `landed`: the ring on the shelf is ready to take over in the same frame.
    func finish(landed: Bool = false) {
        guard !isOver else { return }
        isOver = true
        patience?.cancel()
        link?.invalidate()
        link = nil
        arrived()
        arrived = {}
        landing = nil
        // What is underneath looks the same by now, or is what should be on screen.
        if landed { return leave() }
        UIView.animate(withDuration: 0.2) {
            self.stage.alpha = 0
        } completion: { _ in
            self.leave()
        }
    }

    private func leave() {
        view.layer.removeAllAnimations()
        view.alpha = 1
        stage.removeFromSuperview()
        view.removeFromSuperview()
        ended()
    }
}

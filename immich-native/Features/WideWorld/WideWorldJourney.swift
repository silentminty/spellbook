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

    private init(
        _ view: WideWorldPlaceView, look: Look, ring: WideWorldCamera.Ring, isOut: Bool, in window: UIWindow,
        ended: @escaping () -> Void
    ) {
        self.view = view
        self.ring = ring
        self.isOut = isOut
        self.ended = ended
        assetID = view.asset?.id
        start = look
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        night.frame = stage.bounds
        night.backgroundColor = UIColor(red: 6 / 255, green: 8 / 255, blue: 18 / 255, alpha: 1)
        stage.addSubview(night)
        // The old page fades: under the growing ring, or over the photo, which hasn't moved yet, with its buttons.
        let old = window.snapshotView(afterScreenUpdates: false)
        old?.frame = stage.bounds
        if let old, !isOut { stage.addSubview(old) }
        view.isHidden = false
        view.frame = stage.bounds
        stage.addSubview(view)
        if let old, isOut { stage.addSubview(old) }
        window.addSubview(stage)
        // Its scene has to have the new size before it is drawn.
        view.layoutIfNeeded()
        draw(0)
        if isOut {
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
            UIView.animate(withDuration: 0.08) { self.view.alpha = 1 }
            UIView.animate(withDuration: 0.16, delay: 0.04, options: .curveEaseOut) { [oldPage] in oldPage?.alpha = 0 }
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
            night.alpha = max(0, 1 - 1.6 * t)
        } else {
            look.progress = t
            look.yaw *= 1 - t
        }
        view.look(
            progress: look.progress, yaw: look.yaw, pitch: look.pitch, zoom: look.zoom, size: stage.bounds.size,
            ring: ring)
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

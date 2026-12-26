import SwiftUI
import UIKit

/// The front card of the fan at the top of Home, as its photo's flight to the Viewer and back sees it.
@MainActor final class FanSpot {
    /// The card, upright.
    let anchor = PhotoFlightAnchor()
    /// How the card leans, in degrees.
    var tilt = 0.0
}

/// The photo on its way between the front card of Home's fan and the Viewer. Spec: `docs/spells/tile-flight.md`.
///
/// It travels in a layer over the window while the Viewer comes and goes underneath without a transition of its own.
@MainActor final class FanFlight {
    private static let duration = 0.6
    private static let patience = 1.2

    private let router: Router
    private let window: UIWindow
    private let stage: UIView
    private let photo: TileFlightPhoto
    private let from: TileFlightPlace
    private let assetID: String
    private let spot: FanSpot
    /// The way in: what the Viewer opens. Nil on the way back.
    private let request: ViewerRequest?
    private var target: PhotoFlightAnchor?
    private var aim: TileFlightPlace?
    private var old: UIView?
    /// The fan shows another photo, so this one dissolves into it.
    private var dissolves = false

    private var link: CADisplayLink?
    private var frames = 0
    private var started: CFTimeInterval?
    private var began: CFTimeInterval?
    private var ticked: CFTimeInterval?
    private var steadyFrames = 0
    private var framesSinceLanding: Int?
    private var isOver = false

    private init(
        _ pose: PhotoFlightPose, at place: TileFlightPlace, spot: FanSpot, request: ViewerRequest?, router: Router,
        window: UIWindow
    ) {
        self.router = router
        self.window = window
        self.spot = spot
        self.request = request
        assetID = pose.assetID
        from = place
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        // The Viewer is presented over everything in the window.
        stage.layer.zPosition = 1000
        photo = TileFlightPhoto(image: pose.image, start: place, bounds: window.bounds)
        stage.addSubview(photo)
    }

    // MARK: Starting

    /// False when the photo can't fly, and the Viewer should open as usual.
    static func open(_ request: ViewerRequest, router: Router) -> Bool {
        guard TileFlight.canFly(router), let spot = router.fanSpot,
            let (window, place, pose) = TileFlight.place(of: spot.anchor),
            pose.assetID == request.photos[safe: request.index]?.id,
            YearsAgoFlight.isOnScreen(place.opening, in: window.bounds)
        else { return false }
        FanFlight(pose, at: place, spot: spot, request: request, router: router, window: window).start()
        return true
    }

    /// The Viewer is there and says at `anchor` where its photo is.
    func arrive(at anchor: PhotoFlightAnchor) {
        guard request != nil, target == nil else { return }
        target = anchor
    }

    /// The Viewer's photo goes back to the fan. False when it can't, and the Viewer should close as usual.
    static func close(from anchor: PhotoFlightAnchor, router: Router) -> Bool {
        guard TileFlight.canFly(router), let spot = router.fanSpot,
            let (window, place, pose) = TileFlight.place(of: anchor)
        else { return false }
        let flight = FanFlight(pose, at: place, spot: spot, request: nil, router: router, window: window)
        flight.target = spot.anchor
        flight.start()
        return true
    }

    private func start() {
        draw(0)
        // The card rocks a little and leans in depth; this photo takes over softly.
        photo.alpha = 0
        UIView.animate(withDuration: 0.06) { self.photo.alpha = 1 }
        window.addSubview(stage)
        router.fanFlight = self
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    // MARK: Moving

    @objc private func frame(_ link: CADisplayLink) {
        frames += 1
        if let landed = framesSinceLanding {
            framesSinceLanding = landed + 1
            if landed >= 2 { finish() }
            return
        }
        let start = started ?? link.timestamp
        started = start
        if old == nil {
            // The photo on the screen hides under this one. Then the screen is pictured without it.
            guard link.timestamp - start >= 0.06 else { return }
            if !router.fanPhotoAway {
                router.fanPhotoAway = true
                frames = 0
            }
            guard frames >= 2 else { return }
            started = nil
            return changePages()
        }
        // Something else closed the Viewer meanwhile.
        if let request, router.viewer?.id != request.id { return finish() }
        if let start = began, let ticked { began = start + max(0, link.timestamp - ticked - 1 / 30) }
        ticked = link.timestamp
        let end = target.flatMap(TileFlight.place(of:))
        guard let began else { return seek(end, now: link.timestamp, waited: link.timestamp - start) }

        let t = min(1, (link.timestamp - began) / Self.duration)
        if let end {
            if request != nil, end.pose.assetID == assetID { photo.sharpen(with: end.pose.image) }
            let place = dissolves ? filled(end.place) : end.place
            aim = t < 1 ? aim?.moved(0.25, to: place) ?? place : place
        }
        draw(t)
        if t >= 1 {
            router.fanPhotoAway = false
            framesSinceLanding = 0
        }
    }

    private func changePages() {
        var top = window.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let picture = top?.view.snapshotView(afterScreenUpdates: false) else {
            show(request)
            return finish()
        }
        picture.frame = stage.bounds
        stage.insertSubview(picture, at: 0)
        old = picture
        show(request)
    }

    private func show(_ viewer: ViewerRequest?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { router.viewer = viewer }
    }

    /// Waits for the other end to be on screen and to stand still.
    private func seek(
        _ end: (window: UIWindow, place: TileFlightPlace, pose: PhotoFlightPose)?, now: CFTimeInterval, waited: Double
    ) {
        guard let end, end.window === window, YearsAgoFlight.isOnScreen(end.place.opening, in: window.bounds) else {
            steadyFrames = 0
            if waited > Self.patience { finish() }
            return
        }
        dissolves = end.pose.assetID != assetID
        // The Viewer opened on something else.
        if request != nil, dissolves { return finish() }
        let place = dissolves ? filled(end.place) : end.place
        steadyFrames = place == aim ? steadyFrames + 1 : 0
        aim = place
        if steadyFrames >= 2 { began = now }
    }

    private func filled(_ place: TileFlightPlace) -> TileFlightPlace {
        var place = place
        place.picture = SpinProjector.fillRect(image: photo.imageSize, in: place.opening)
        return place
    }

    /// Everything as it is `t` of the way.
    private func draw(_ t: Double) {
        let eased = TileFlightPlace.eased(t)
        let place = from.moved(eased, to: aim ?? from)
        photo.place(place, spread: request == nil ? 1 - eased : eased)
        // The card leans; in the Viewer the photo is upright.
        let angle = spot.tilt * (request == nil ? eased : 1 - eased) * .pi / 180
        let x = place.opening.midX - stage.bounds.midX, y = place.opening.midY - stage.bounds.midY
        photo.transform = CGAffineTransform(translationX: x, y: y).rotated(by: angle).translatedBy(x: -x, y: -y)
        if t > 0 { photo.alpha = dissolves ? 1 - TileFlightPlace.part(t, from: 0.6, to: 1) : 1 }
        old?.alpha = max(0, 1 - 1.8 * eased)
    }

    private func finish() {
        guard !isOver else { return }
        isOver = true
        link?.invalidate()
        link = nil
        stage.isUserInteractionEnabled = false
        router.fanPhotoAway = false
        router.fanFlight = nil
        UIView.animate(withDuration: 0.22) {
            self.stage.alpha = 0
        } completion: { _ in
            self.stage.removeFromSuperview()
        }
    }
}

import SwiftUI
import UIKit

/// The front card of the fan at the top of Home, as its photo's flight to the Viewer and back sees it.
@MainActor final class FanSpot {
    /// The front card, upright.
    let anchor = PhotoFlightAnchor()
    /// Regular-width iPad Bento clips the fan before it reaches the day buttons.
    var clip: HomeProbe?
    /// How the cards on screen lie, front first.
    var leans: [FanLean] = []
    /// How far down each card is at the moment.
    var bobs = [CGFloat](repeating: 0, count: 4)
    /// The cards' photos, as far as they are loaded.
    var pictures: () -> [UIImage?] = { [] }
}

/// How a card of the fan lies, seen from the front card's place.
nonisolated struct FanLean: Equatable {
    /// How far to the right its middle is.
    var x: CGFloat = 0
    /// In degrees.
    var tilt = 0.0
    /// Around the upright axis, in degrees.
    var turn = 0.0
    var scale: CGFloat = 1

    /// What `HomeView` does to a card of `size`, around the card's middle. `amount`: 0 is upright.
    func transform(size: CGSize, bob: CGFloat, amount: Double = 1) -> CATransform3D {
        var depth = CATransform3DIdentity
        depth.m34 = -0.3 / max(1, size.width, size.height)
        var result = CATransform3DMakeTranslation(0, bob * amount, 0)
        result = CATransform3DConcat(result, CATransform3DMakeRotation(turn * amount * .pi / 180, 0, 1, 0))
        result = CATransform3DConcat(result, depth)
        // Flat again, or the cards would cut through each other.
        result.m13 = 0
        result.m23 = 0
        result.m43 = 0
        result.m34 = 0
        result = CATransform3DConcat(result, CATransform3DMakeRotation(tilt * amount * .pi / 180, 0, 0, 1))
        let factor = 1 + (scale - 1) * amount
        result = CATransform3DConcat(result, CATransform3DMakeScale(factor, factor, 1))
        return CATransform3DConcat(result, CATransform3DMakeTranslation(x * amount, 0, 0))
    }

    /// The window edges are measured from the front card, which can sit well left of center.
    func aside(card: CGFloat, in edges: CGRect) -> FanLean {
        let side: CGFloat = x < 0 ? -1 : 1
        var lean = self
        lean.x = (side < 0 ? edges.minX : edges.maxX) + side * card * 0.8
        lean.tilt += Double(side) * 10
        return lean
    }

    func moved(_ amount: Double, to end: FanLean) -> FanLean {
        FanLean(
            x: x + (end.x - x) * amount, tilt: tilt + (end.tilt - tilt) * amount,
            turn: turn + (end.turn - turn) * amount, scale: scale + (end.scale - scale) * amount)
    }
}

/// A picture of one card of the fan.
private final class FanCardPicture: UIView {
    let depth: Int
    private let lean: FanLean

    init(image: UIImage, lean: FanLean, depth: Int, corner: CGFloat, size: CGSize) {
        self.depth = depth
        self.lean = lean
        super.init(frame: CGRect(origin: .zero, size: size))
        let picture = UIImageView(image: image)
        picture.frame = bounds
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerCurve = .continuous
        picture.layer.cornerRadius = corner
        picture.layer.borderWidth = 1
        picture.layer.borderColor = UIColor(white: 1, alpha: 0.22).cgColor
        addSubview(picture)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 24
        layer.shadowOffset = CGSize(width: 0, height: 14)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: corner).cgPath
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    /// `away`: 0 in the fan, 1 past the edge of the screen. The front card never leaves this way.
    func place(away: Double, bob: CGFloat, in edges: CGRect) {
        let place = depth == 0 ? lean : lean.moved(away, to: lean.aside(card: bounds.width, in: edges))
        transform3D = place.transform(size: bounds.size, bob: bob)
    }
}

/// The photo on its way between the front card of Home's fan and the Viewer. Spec: `docs/spells/tile-flight.md`.
///
/// It travels in a layer over the window while the Viewer comes and goes underneath without a transition of its own. The
/// other cards leave past the edges of the screen and come back from there.
@MainActor final class FanFlight {
    private static let duration = TileMotion.duration
    private static let patience = 1.2

    private let router: Router
    private let window: UIWindow
    private let stage: UIView
    private let backdrop = UIView()
    private let photo: TileFlightPhoto
    private let from: TileFlightPlace
    private let assetID: String
    private let spot: FanSpot
    /// The way in: what the Viewer opens. Nil on the way back.
    private let request: ViewerRequest?
    private var target: PhotoFlightAnchor?
    private var aim: TileFlightPlace?
    private var old: UIView?
    private var cards: [FanCardPicture] = []
    private var hasChangedPages = false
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
        photo.restingShadow = 0.45
        stage.addSubview(backdrop)
        stage.addSubview(photo)
    }

    // MARK: Starting

    /// False when the photo can't fly, and the Viewer should open as usual.
    static func open(_ request: ViewerRequest, router: Router) -> Bool {
        guard let spot = router.fanSpot, TileFlight.canFly(router, padBentoFan: spot.clip != nil),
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
        guard let spot = router.fanSpot, TileFlight.canFly(router, padBentoFan: spot.clip != nil),
            let (window, place, pose) = TileFlight.place(of: anchor)
        else { return false }
        // A full-screen cover can detach Home. In that case seek the new position after dismissal.
        if spot.clip != nil, let view = spot.anchor.view, view.window === window,
            !YearsAgoFlight.isOnScreen(view.convert(view.bounds, to: window), in: window.bounds)
        {
            return false
        }
        let flight = FanFlight(pose, at: place, spot: spot, request: nil, router: router, window: window)
        flight.target = spot.anchor
        flight.start()
        return true
    }

    private func start() {
        if request != nil { layCards(around: from) }
        draw(0)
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
            // What is on the screen hides under these pictures. Then the screen is pictured without it.
            if !router.fanPhotoAway { router.fanPhotoAway = true }
            guard frames >= 3 else { return }
            return pictureScreen()
        }
        if !hasChangedPages {
            hasChangedPages = true
            started = nil
            return show(request)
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

    private func pictureScreen() {
        var top = window.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let picture = top?.view.snapshotView(afterScreenUpdates: false) else {
            show(request)
            return finish()
        }
        picture.frame = stage.bounds
        stage.insertSubview(picture, at: 0)
        old = picture
        guard request != nil else { return }
        // The system moves these, so they go on while the Viewer is being built.
        UIView.animate(withDuration: Self.duration + 0.1, delay: 0, options: .curveEaseOut) {
            for card in self.cards { self.place(card, away: 1) }
        }
    }

    /// Pictures of the fan's cards behind the photo, where they lie when the front one is at `place`.
    private func layCards(around place: TileFlightPlace) {
        // Only the other cards stay inside the fan's clip. The traveling photo crosses the whole window.
        backdrop.frame = stage.bounds
        if let view = spot.clip?.view, view.window === window {
            backdrop.frame = view.convert(view.bounds, to: window)
            backdrop.bounds.origin = backdrop.frame.origin
            backdrop.clipsToBounds = true
        }
        for (depth, image) in spot.pictures().enumerated() {
            // The photo itself is the front card, unless the fan shows another one.
            guard let image, let lean = spot.leans[safe: depth], depth > 0 || dissolves else { continue }
            let card = FanCardPicture(
                image: image, lean: lean, depth: depth, corner: place.corner, size: place.opening.size)
            card.center = CGPoint(x: place.opening.midX, y: place.opening.midY)
            backdrop.insertSubview(card, at: 0)
            cards.append(card)
        }
    }

    private func place(_ card: FanCardPicture, away: Double) {
        let origin = spot.clip == nil ? stage.bounds.midX : card.center.x
        let edges = stage.bounds.offsetBy(dx: -origin, dy: 0)
        card.place(away: away, bob: spot.bobs[safe: card.depth] ?? 0, in: edges)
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
            // Once Home is attached again, a scrolled-away fan has nowhere to land.
            if request == nil, spot.clip != nil, end?.window === window { return finish() }
            if waited > Self.patience { finish() }
            return
        }
        dissolves = end.pose.assetID != assetID
        // The Viewer opened on something else.
        if request != nil, dissolves { return finish() }
        let place = dissolves ? filled(end.place) : end.place
        steadyFrames = place == aim ? steadyFrames + 1 : 0
        aim = place
        guard steadyFrames >= 1 else { return }
        if request == nil { layCards(around: place) }
        began = now
        draw(0)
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
        // The card leans; in the Viewer the photo is upright. On the way it comes a little closer.
        let lean = (spot.leans.first ?? FanLean()).transform(
            size: place.opening.size, bob: spot.bobs.first ?? 0, amount: request == nil ? eased : 1 - eased)
        let closer = 1 + 0.24 * eased * (1 - eased)
        let x = place.opening.midX - stage.bounds.midX, y = place.opening.midY - stage.bounds.midY
        photo.transform3D = CATransform3DConcat(
            CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), lean),
            CATransform3DConcat(CATransform3DMakeScale(closer, closer, 1), CATransform3DMakeTranslation(x, y, 0)))
        // On the way in they are leaving by themselves.
        if request == nil || old == nil {
            for card in cards { self.place(card, away: request == nil ? 1 - eased : 0) }
        }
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
        UIView.animate(withDuration: TileMotion.fade) {
            self.stage.alpha = 0
        } completion: { _ in
            self.stage.removeFromSuperview()
        }
    }
}

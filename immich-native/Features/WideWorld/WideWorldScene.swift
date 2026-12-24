import SwiftUI
import SceneKit
import CoreMotion
import simd

/// Everything on the Wide world page that moves: the two places, the step in and out, the finger, the phone's
/// turn, the ring's slow turn and the strip's window. It is plain UIKit, so nothing redraws SwiftUI for a frame.
@MainActor final class WideWorldController: NSObject, UIGestureRecognizerDelegate {
    /// How much a drag turns the ring, in degrees for each point.
    private static let ringDegreesPerPoint = 0.38
    private static let settleTime = 0.3

    /// The place on show and its neighbor. Which is which changes with `front`.
    private lazy var placeViews = [WideWorldPlaceView(), WideWorldPlaceView()]
    private var front = 0
    private var shown: WideWorldPlaceView { placeViews[front] }
    private var spare: WideWorldPlaceView { placeViews[1 - front] }

    private weak var stage: WideWorldStageView?
    private weak var strip: WideWorldStripView?

    private var places: [Asset] = []
    private var index = 0
    /// The way of the last change of place: the neighbor kept ready is that way.
    private var heading = 1

    private var turning = WideWorldTurning()
    private var flight = WideWorldFlight(inside: false)
    private var slow = WideWorldSlowTurn()
    /// Where you looked at each place you turned, while the page is open.
    private var looks: [String: (yaw: Double, pitch: Double)] = [:]
    /// Whether you have looked anywhere yourself; until then a 360° photo may set where it starts.
    private var moved = false
    private var phoneTurn = 0.0
    /// The turn a 360° photo's own start view takes during the step in.
    private var aim: (from: Double, to: Double, pitch: Double, start: Double)?

    private var pipeline: ImagePipeline?
    private var client: ImmichClient?

    private var motionToken: SharedDeviceMotion.Token?
    private var orientation: UIInterfaceOrientation = .portrait
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    private var arrival: Task<Void, Never>?
    /// The touch now down only stopped something, the momentum or the arrival, so it isn't a tap.
    private var touchOnlyStopped = false
    /// Whether the page is on top and the app active.
    private var active = false
    private var reduceMotion = false
    /// Whether turning the phone turns the view.
    private var followsPhone = false
    private var dragging = false

    /// The finger's vertical drag to another place, and how far the photo on show has moved.
    private var swiping = false
    private var drag = 0.0
    private var offset = 0.0
    private var settle: UIViewPropertyAnimator?
    private var vertical: Bool?
    private var pinched = false

    /// A tap on the photo, standing inside.
    var onTap: () -> Void = {}
    /// The first drag, or the first real turn of the phone.
    var onTurned: () -> Void = {}
    /// A step in (true) or out has begun.
    var onStep: (Bool) -> Void = { _ in }
    /// Another place has settled on screen.
    var onPlace: (Asset) -> Void = { _ in }

    private var size: CGSize {
        if let size = stage?.bounds.size, size.width > 0, size.height > 0 { return size }
        return CGSize(width: 390, height: 844)
    }
    private var aspect: Double { size.width / size.height }

    // MARK: Opening and closing

    func configure(pipeline: ImagePipeline, client: ImmichClient) {
        self.pipeline = pipeline
        self.client = client
    }

    /// Puts `asset` on show, one of `places`, at the ring or inside as the page already is.
    func show(_ asset: Asset, in places: [Asset]) {
        stopSettling()
        stopCoasting()
        remember()
        self.places = places
        index = places.firstIndex { $0.id == asset.id } ?? 0
        if spare.asset?.id == asset.id {
            front = 1 - front
        } else if shown.asset?.id != asset.id {
            shown.show(asset)
        }
        adopt()
        arrange()
        startLoading()
    }

    /// The collection changed; the place on show stays.
    func update(_ places: [Asset]) {
        // First, because it can put another place on show.
        stopSettling()
        guard let id = shown.asset?.id, let now = places.firstIndex(where: { $0.id == id }) else {
            self.places = places
            return
        }
        self.places = places
        index = now
        loadNeighbor()
        arrange()
    }

    /// The page opens: at the ring, and after about a second inside, unless a touch keeps you out. Under Reduce
    /// Motion it opens inside.
    func open(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        flight = WideWorldFlight(inside: reduceMotion)
        onStep(reduceMotion)
        apply()
        guard !reduceMotion else { return }
        cancelArrival()
        arrival = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled, let self else { return }
            self.arrival = nil
            guard self.active else { return }
            self.step(inside: true)
        }
    }

    private func cancelArrival() {
        arrival?.cancel()
        arrival = nil
    }

    func setReduceMotion(_ on: Bool) {
        reduceMotion = on
        if on {
            cancelArrival()
            finishFlight()
        }
        updateActivity()
    }

    func setFollowsPhone(_ on: Bool) {
        followsPhone = on
        updateActivity()
    }

    func setActive(_ on: Bool) {
        active = on
        if !on {
            cancelArrival()
            stopSettling()
            stopCoasting()
            finishFlight()
        }
        updateActivity()
    }

    /// The page left the screen: nothing moves and nothing loads until `resume`.
    func suspend() {
        setActive(false)
        for view in placeViews {
            view.load?.cancel()
            view.load = nil
        }
    }

    func resume() {
        apply()
        startLoading()
    }

    private func adopt() {
        guard let asset = shown.asset else { return }
        let look = looks[asset.id]
        moved = look != nil
        phoneTurn = 0
        aim = nil
        slow = WideWorldSlowTurn()
        turning = WideWorldTurning(limit: shown.wall.yawLimit(aspect: aspect), followsPitch: shown.wall.isSphere,
                                   yaw: look?.yaw ?? 0, pitch: look?.pitch ?? 0)
        strip?.setPicture(shown.picture)
    }

    private func remember() {
        guard let id = shown.asset?.id, moved || turning.yaw != 0 else { return }
        looks[id] = (turning.yaw, turning.pitch)
    }

    // MARK: Pictures

    private func startLoading() {
        load(shown, sharpest: true)
        loadNeighbor()
    }

    /// Keeps the next place that way ready, or the one the other way at an end.
    private func loadNeighbor() {
        let neighbor = places.indices.contains(index + heading) ? index + heading : index - heading
        guard places.indices.contains(neighbor), places[neighbor].id != shown.asset?.id else {
            spare.release()
            return
        }
        prepare(places[neighbor])
    }

    private func prepare(_ asset: Asset) {
        if spare.asset?.id != asset.id { spare.show(asset) }
        load(spare, sharpest: false)
        applySpare()
    }

    /// Only the place on show goes beyond the preview, so there are never more than two large pictures.
    private func load(_ view: WideWorldPlaceView, sharpest: Bool) {
        guard let asset = view.asset, let pipeline, let client else { return }
        // The best there is at once, so the wall is never blank.
        if view.picture == nil, let image = WideWorldImages.cached(asset, pipeline: pipeline) {
            view.set(image)
            arrived(view)
        }
        if view.load != nil, view.loadsSharpest || !sharpest { return }
        view.load?.cancel()
        view.loadsSharpest = sharpest
        let scale = stage?.traitCollection.displayScale ?? 3
        let neededHeight = sharpest ? size.height * scale : 0
        view.load = Task { [weak self, weak view] in
            // A late picture must never land on another place's wall.
            @MainActor func put(_ image: UIImage) {
                guard !Task.isCancelled, let view, view.asset?.id == asset.id, view.originalID != asset.id else { return }
                view.set(image)
                self?.arrived(view)
            }
            if asset.isPhotoSphere {
                guard view?.originalID != asset.id else { return }
                // The original says how much of the sphere the photo covers, so it is what a 360° photo ends on.
                async let original = sharpest ? SphereImage.load(assetID: asset.id, client: client) : nil
                if let preview = try? await pipeline.image(asset.id, .preview, maxPixel: WideWorldImages.maxPixel) {
                    put(preview)
                }
                if let sphere = await original, !Task.isCancelled, let view, view.asset?.id == asset.id {
                    view.set(sphere, assetID: asset.id)
                    self?.arrived(view)
                }
            } else {
                await WideWorldImages.load(asset, pipeline: pipeline, neededHeight: neededHeight) { put($0) }
            }
        }
    }

    private func arrived(_ view: WideWorldPlaceView) {
        guard view === shown else { return applySpare() }
        // A 360° photo's own start view, if nobody has looked around yet.
        if flight.isInside, !moved, view.originalID != nil, let start = view.initialView {
            turning.look(yaw: start.yaw, pitch: start.pitch)
        } else if flight.goingIn, !flight.isSettled, aim == nil {
            aimAtStart()
        }
        strip?.setPicture(view.picture)
        apply()
    }

    // MARK: The views

    func attach(_ stage: WideWorldStageView) {
        self.stage = stage
        for view in placeViews { stage.addSubview(view) }
        arrange()
    }

    func attach(_ strip: WideWorldStripView) {
        self.strip = strip
        strip.setPicture(shown.picture)
        apply()
    }

    /// The screen changed size or shape.
    func layout() {
        stopSettling()
        turning.setLimit(shown.wall.yawLimit(aspect: aspect))
        arrange()
    }

    /// Puts the two places where they belong: the neighbor a screen above or below, following the one on show.
    private func arrange() {
        position()
        apply()
        applySpare()
    }

    /// Only where the two are on screen: following the finger doesn't change what they show.
    private func position() {
        let bounds = CGRect(origin: .zero, size: size)
        shown.frame = bounds.offsetBy(dx: 0, dy: offset)
        let side = offset < 0 ? 1.0 : offset > 0 ? -1 : Double(heading)
        spare.frame = bounds.offsetBy(dx: 0, dy: offset + side * size.height)
        spare.isHidden = false
    }

    private func apply() {
        shown.look(progress: flight.eased, yaw: turning.yaw, pitch: turning.pitch, size: size)
        strip?.show(WideWorldStrip(wall: shown.wall, crop: shown.crop), yaw: turning.yaw,
                    horizontalFOV: shown.wall.horizontalFOV(aspect: aspect))
    }

    private func applySpare() {
        guard let asset = spare.asset else { return }
        let look = looks[asset.id]
        var turn = WideWorldTurning(limit: spare.wall.yawLimit(aspect: aspect), followsPitch: spare.wall.isSphere)
        turn.look(yaw: look?.yaw ?? 0, pitch: look?.pitch ?? 0)
        spare.look(progress: flight.eased, yaw: turn.yaw, pitch: turn.pitch, size: size)
    }

    /// Where the photo is on screen, for its flight to All photos. Nil unless you are standing still inside it:
    /// All photos then opens the usual way.
    func flightPose(assetID: String) -> PhotoFlightPose? {
        guard flight.isInside, settle == nil, offset == 0, shown.asset?.id == assetID, let picture = shown.picture else { return nil }
        return PhotoFlightPose(assetID: assetID, image: picture,
                               frame: shown.wall.flatFrame(yaw: turning.yaw, pitch: turning.pitch, size: size, crop: shown.crop))
    }

    // MARK: Stepping in and out

    func step(inside: Bool) {
        cancelArrival()
        guard flight.goingIn != inside else { return }
        stopCoasting()
        stopSettling()
        aim = nil
        if inside { aimAtStart() }
        flight.go(inside: inside)
        onStep(inside)
        if reduceMotion {
            crossfade { [self] in finishFlight() }
        }
        updateActivity()
    }

    /// Turns to the 360° photo's own start view on the way in, unless you have looked around.
    private func aimAtStart() {
        guard !moved, shown.originalID != nil, let start = shown.initialView else { return }
        aim = (turning.yaw, turning.yaw + SphereMath.wrapYaw(start.yaw - turning.yaw), start.pitch, flight.progress)
    }

    /// Ends a step at once, as if it had run to its end.
    private func finishFlight() {
        guard !flight.isSettled else { return }
        flight.finish()
        applyAim()
        apply()
        applySpare()
    }

    private func applyAim() {
        guard let aim else { return }
        let done = max(0, min(1, (flight.progress - aim.start) / max(1e-6, 1 - aim.start)))
        let eased = done * done * (3 - 2 * done)
        turning.look(yaw: aim.from + (aim.to - aim.from) * eased, pitch: aim.pitch * eased)
        if flight.isSettled { self.aim = nil }
    }

    private func crossfade(_ change: @escaping () -> Void) {
        guard let stage else { return change() }
        UIView.animate(withDuration: 0.15, animations: { stage.alpha = 0 }) { _ in
            change()
            UIView.animate(withDuration: 0.2) { stage.alpha = 1 }
        }
    }

    // MARK: Changing places

    /// To the next place (1) or the one before (-1), without a finger.
    func changePlace(by step: Int) {
        cancelArrival()
        stopCoasting()
        // Before looking at the index, which a slide still under way changes.
        stopSettling()
        guard places.indices.contains(index + step) else { return }
        heading = step
        prepare(places[index + step])
        if reduceMotion {
            crossfade { [self] in finishChange(step) }
        } else {
            arrange()
            slide(to: -Double(step) * size.height, then: step)
        }
    }

    private func slide(to target: Double, then step: Int) {
        let animator = UIViewPropertyAnimator(duration: Self.settleTime, curve: .easeOut) { [self] in
            let bounds = CGRect(origin: .zero, size: size)
            shown.frame = bounds.offsetBy(dx: 0, dy: target)
            let side = offset < 0 ? 1.0 : offset > 0 ? -1 : Double(step == 0 ? heading : step)
            spare.frame = bounds.offsetBy(dx: 0, dy: target + side * size.height)
        }
        animator.addCompletion { [weak self] _ in
            guard let self else { return }
            self.settle = nil
            self.finishChange(step)
        }
        settle = animator
        animator.startAnimation()
    }

    private func finishChange(_ step: Int) {
        offset = 0
        drag = 0
        guard step != 0, places.indices.contains(index + step), let next = spare.asset,
              next.id == places[index + step].id else {
            arrange()
            return
        }
        remember()
        // The one that was on show keeps only what a neighbor needs.
        shown.load?.cancel()
        shown.load = nil
        front = 1 - front
        index += step
        heading = step
        adopt()
        arrange()
        startLoading()
        updateActivity()
        onPlace(next)
    }

    /// Ends a slide at once, as if it had run to its end.
    private func stopSettling() {
        if let settle {
            settle.stopAnimation(false)
            settle.finishAnimation(at: .end)
        }
        if swiping || offset != 0 {
            swiping = false
            offset = 0
            drag = 0
            arrange()
        }
    }

    // MARK: The phone and the clock

    /// Motion runs only standing inside, on top and active; the display link only while something moves.
    private func updateActivity() {
        setMotion(active && followsPhone && !reduceMotion && flight.isInside)
        // Under Reduce Motion a step is a crossfade, not a movement.
        let wanted = (!flight.isSettled && !reduceMotion) || turning.isCoasting || slowTurning
        if wanted, link == nil {
            lastFrame = nil
            link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
        } else if !wanted {
            link?.invalidate()
            link = nil
        }
    }

    private var slowTurning: Bool {
        active && !reduceMotion && flight.isAtRing && !dragging && shown.asset != nil
            && turning.limit.map { $0 > 0 } ?? true
    }

    @objc private func frame(_ link: CADisplayLink) {
        let seconds = lastFrame.map { link.timestamp - $0 } ?? link.duration
        lastFrame = link.timestamp
        if !flight.isSettled, !reduceMotion {
            flight.advance(seconds: seconds)
            applyAim()
            // The neighbor is off screen: it only has to be right once the step is over.
            if flight.isSettled { applySpare() }
        }
        if turning.isCoasting {
            turning.coast(seconds: seconds)
        } else if slowTurning {
            turning.look(yaw: slow.step(turning.yaw, limit: turning.limit, seconds: seconds), pitch: turning.pitch)
        }
        apply()
        updateActivity()
    }

    func stopCoasting() {
        turning.stop()
    }

    private func setMotion(_ on: Bool) {
        if on {
            guard motionToken == nil else { return }
            turning.releasePhone()
            motionToken = SharedDeviceMotion.shared.start { [weak self] sample in self?.follow(sample.rotation) }
        } else {
            if let motionToken { SharedDeviceMotion.shared.stop(motionToken) }
            motionToken = nil
            turning.releasePhone()
        }
    }

    private func follow(_ rotation: CMRotationMatrix) {
        let now = stage?.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait
        if now != orientation {
            orientation = now
            turning.releasePhone()
        }
        guard let angles = WideWorldTurning.PhoneAngles(view: SphereMath.gyroView(rotation, orientation: now)) else {
            turning.releasePhone()
            return
        }
        let before = (turning.yaw, turning.pitch)
        turning.phone(angles)
        let turned = abs(SphereMath.wrapYaw(turning.yaw - before.0)) + abs(turning.pitch - before.1)
        // A phone held still isn't perfectly still: don't redraw for nothing, or count it as a turn.
        guard turned > 0.01 else { return }
        if turned > 0.15 {
            phoneTurn += turned
            if phoneTurn > 12 { markMoved() }
        }
        apply()
    }

    private func markMoved() {
        moved = true
        aim = nil
        onTurned()
    }

    // MARK: The finger

    /// A finger on the photo keeps you where you are and stops the momentum.
    func touchDown() {
        touchOnlyStopped = turning.isCoasting || arrival != nil
        cancelArrival()
        stopCoasting()
    }

    @objc func tapped() {
        guard !touchOnlyStopped, flight.isSettled, settle == nil, offset == 0 else { return }
        if flight.isInside { onTap() } else { step(inside: true) }
    }

    @objc func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinched = false
        case .changed where !pinched:
            if gesture.scale < 0.85, flight.goingIn {
                pinched = true
                step(inside: false)
            } else if gesture.scale > 1.18, !flight.goingIn {
                pinched = true
                step(inside: true)
            }
        default:
            break
        }
    }

    /// Inside a 360° photo the finger looks in every direction.
    private var looksAround: Bool { shown.wall.isSphere && flight.goingIn }

    /// Sideways turns the view; up and down goes to another place, except inside a 360° photo, where it looks up
    /// and down. A drag keeps to the way it began.
    @objc func panned(_ gesture: UIPanGestureRecognizer) {
        guard let stage else { return }
        let translation = gesture.translation(in: stage)
        gesture.setTranslation(.zero, in: stage)
        switch gesture.state {
        case .began:
            // First, because it can put another place on show.
            stopSettling()
            stopCoasting()
            vertical = WideWorldSwipe.changesPlace(dx: translation.x, dy: translation.y, looksAround: looksAround)
            if vertical == true { finishFlight() }
            dragging = true
            moveBy(translation)
        case .changed:
            moveBy(translation)
        case .ended, .cancelled, .failed:
            dragging = false
            let velocity = gesture.velocity(in: stage)
            if vertical == true {
                swiping = false
                let step = gesture.state == .ended
                    ? WideWorldSwipe.step(drag: drag, velocity: velocity.y, index: index, count: places.count, height: size.height) : 0
                if reduceMotion {
                    offset = 0
                    drag = 0
                    if step != 0 { changePlace(by: step) }
                } else {
                    slide(to: -Double(step) * size.height, then: step)
                }
            } else if vertical == false, gesture.state == .ended {
                turning.fling(vx: velocity.x, vy: looksAround ? velocity.y : 0, degreesPerPoint: degreesPerPoint)
            }
            vertical = nil
            updateActivity()
        default:
            break
        }
    }

    private var degreesPerPoint: Double {
        guard flight.goingIn else { return Self.ringDegreesPerPoint }
        // In the middle of the screen, where a panorama's lens is narrow enough to count as even.
        return 2 * tan(shown.wall.verticalFOV(aspect: aspect) * .pi / 360) / size.height * 180 / .pi
    }

    private func moveBy(_ translation: CGPoint) {
        guard vertical == true else {
            turning.drag(dx: translation.x, dy: looksAround ? translation.y : 0, degreesPerPoint: degreesPerPoint)
            markMoved()
            apply()
            updateActivity()
            return
        }
        swiping = true
        drag += translation.y
        // Under Reduce Motion the places don't slide with the finger.
        guard !reduceMotion else { return }
        offset = WideWorldSwipe.offset(drag: drag, index: index, count: places.count, height: size.height)
        let step = offset < 0 ? 1 : -1
        if offset != 0, places.indices.contains(index + step), spare.asset?.id != places[index + step].id {
            prepare(places[index + step])
        }
        position()
        // Past the last place there is nothing to show, not even the neighbor from the other side.
        spare.isHidden = offset != 0 && !places.indices.contains(index + step)
    }

    /// The window on the strip is dragged: it goes with the finger.
    @objc func stripPanned(_ gesture: UIPanGestureRecognizer) {
        guard let strip else { return }
        let dx = gesture.translation(in: strip).x
        gesture.setTranslation(.zero, in: strip)
        guard gesture.state == .began || gesture.state == .changed else { return }
        stopCoasting()
        turning.turn(yaw: WideWorldStrip(wall: shown.wall, crop: shown.crop).degrees(forDrag: dx, width: strip.pictureWidth), pitch: 0)
        markMoved()
        apply()
    }

    /// A step on the strip without a finger, for VoiceOver: two thirds of what is on screen.
    func nudge(_ direction: Double) {
        stopCoasting()
        turning.turn(yaw: direction * shown.wall.horizontalFOV(aspect: aspect) * 2 / 3, pitch: 0)
        markMoved()
        apply()
    }

    /// The screen's left edge stays free for swiping back.
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture is UIPinchGestureRecognizer || gesture.location(in: nil).x > 24
    }
}

private extension UIView {
    /// Swiping back by dragging anywhere waits until this drag has given up.
    func takePriorityOverSwipeBack(_ pan: UIGestureRecognizer) {
        let controller = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
        controller?.navigationController?.interactiveContentPopGestureRecognizer?.require(toFail: pan)
    }
}

/// Holds the two places and takes the touches.
final class WideWorldStageView: UIView {
    weak var controller: WideWorldController?
    private var pan: UIPanGestureRecognizer?
    private var laidOut = CGSize.zero

    func install(_ controller: WideWorldController) {
        self.controller = controller
        backgroundColor = .black
        clipsToBounds = true
        let pan = UIPanGestureRecognizer(target: controller, action: #selector(WideWorldController.panned(_:)))
        pan.delegate = controller
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        self.pan = pan
        addGestureRecognizer(UITapGestureRecognizer(target: controller, action: #selector(WideWorldController.tapped)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: controller, action: #selector(WideWorldController.pinched(_:))))
        controller.attach(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The places are subviews that move by themselves; only a new size needs them put back.
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        controller?.layout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let pan { takePriorityOverSwipeBack(pan) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        controller?.touchDown()
        super.touchesBegan(touches, with: event)
    }
}

struct WideWorldSceneView: UIViewRepresentable {
    let controller: WideWorldController

    func makeUIView(context: Context) -> WideWorldStageView {
        let view = WideWorldStageView()
        view.install(controller)
        return view
    }

    func updateUIView(_ view: WideWorldStageView, context: Context) {}

    static func dismantleUIView(_ view: WideWorldStageView, coordinator: ()) {
        view.controller?.setActive(false)
    }
}

/// The whole photo, dimmed outside a bright window with a white edge.
final class WideWorldStripView: UIView {
    static let size = CGSize(width: 204, height: 48)
    private static let pictureSize = CGSize(width: 196, height: 36)

    private weak var controller: WideWorldController?
    private let pictureView = UIImageView()
    private let shade = CAShapeLayer()
    private let edges = [CALayer(), CALayer()]
    private var pan: UIPanGestureRecognizer?

    var pictureWidth: Double { Self.pictureSize.width }

    init(controller: WideWorldController) {
        self.controller = controller
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        backgroundColor = UIColor(white: 0, alpha: 0.4)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        pictureView.frame = CGRect(origin: CGPoint(x: (Self.size.width - Self.pictureSize.width) / 2,
                                                   y: (Self.size.height - Self.pictureSize.height) / 2), size: Self.pictureSize)
        pictureView.clipsToBounds = true
        pictureView.layer.cornerRadius = 10
        pictureView.layer.cornerCurve = .continuous
        pictureView.backgroundColor = UIColor(white: 1, alpha: 0.08)
        addSubview(pictureView)

        shade.fillColor = UIColor(white: 0, alpha: 0.55).cgColor
        shade.fillRule = .evenOdd
        pictureView.layer.addSublayer(shade)
        for edge in edges {
            edge.borderColor = UIColor.white.cgColor
            edge.borderWidth = 2
            edge.cornerRadius = 4
            pictureView.layer.addSublayer(edge)
        }

        let pan = UIPanGestureRecognizer(target: controller, action: #selector(WideWorldController.stripPanned(_:)))
        pan.delegate = controller
        addGestureRecognizer(pan)
        self.pan = pan

        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = "Turn the view"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize { Self.size }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let pan { takePriorityOverSwipeBack(pan) }
    }

    override func accessibilityIncrement() { controller?.nudge(1) }
    override func accessibilityDecrement() { controller?.nudge(-1) }

    func setPicture(_ image: UIImage?) {
        // Every x of the picture must be a place on the wall: a photo wider than the strip is squeezed, not cut.
        let wider = image.map { $0.size.width / max(1, $0.size.height) > Self.pictureSize.width / Self.pictureSize.height } ?? false
        pictureView.contentMode = wider ? .scaleToFill : .scaleAspectFill
        pictureView.image = image
    }

    func show(_ strip: WideWorldStrip, yaw: Double, horizontalFOV: Double) {
        let windows = strip.windows(yaw: yaw, horizontalFOV: horizontalFOV, width: pictureWidth)
        let height = Self.pictureSize.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = UIBezierPath(rect: CGRect(origin: .zero, size: Self.pictureSize))
        for (index, edge) in edges.enumerated() {
            edge.isHidden = index >= windows.count
            guard index < windows.count else { continue }
            let window = windows[index]
            edge.frame = CGRect(x: window.lowerBound, y: 0, width: window.upperBound - window.lowerBound, height: height)
            // Only the part on the picture is cut out of the shade; the even-odd rule would darken the rest.
            path.append(UIBezierPath(rect: edge.frame.intersection(CGRect(origin: .zero, size: Self.pictureSize))))
        }
        shade.path = path.cgPath
        CATransaction.commit()
    }
}

struct WideWorldStripControl: UIViewRepresentable {
    let controller: WideWorldController

    func makeUIView(context: Context) -> WideWorldStripView {
        let view = WideWorldStripView(controller: controller)
        controller.attach(view)
        return view
    }

    func updateUIView(_ view: WideWorldStripView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WideWorldStripView, context: Context) -> CGSize? {
        WideWorldStripView.size
    }
}

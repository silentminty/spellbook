import SwiftUI
import SceneKit
import CoreMotion
import simd

/// Everything on the Wide world page that moves: the photo, the step in and out, the finger, the phone's
/// turn, the ring's slow turn and the strip's window. It is plain UIKit, so nothing redraws SwiftUI for a frame.
@MainActor final class WideWorldController: NSObject, UIGestureRecognizerDelegate {
    /// How much a drag turns the ring, in degrees for each point.
    private static let ringDegreesPerPoint = 0.38

    private lazy var shown = WideWorldPlaceView()

    private weak var stage: WideWorldStageView?
    private weak var strip: WideWorldStripView?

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
    /// The view is on its way to All places.
    private var isLent = false

    /// How much closer the photo has been brought, standing inside, and how much when the pinch began.
    private var zoom = 1.0
    private var zoomAtPinch = 1.0
    /// Where a double tap is taking the zoom.
    private var zoomGoal: Double?
    /// This pinch has already stepped in or out.
    private var pinchStepped = false
    /// The fingers now down have pinched, so what is left of them doesn't turn the view.
    private var touchPinched = false

    /// A tap on the photo, standing inside.
    var onTap: () -> Void = {}
    /// The first drag, or the first real turn of the phone.
    var onTurned: () -> Void = {}
    /// A step in (true) or out has begun.
    var onStep: (Bool) -> Void = { _ in }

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

    /// Puts `asset` on show, at the ring or inside as the page already is.
    func show(_ asset: Asset) {
        stopCoasting()
        remember()
        if shown.asset?.id != asset.id { shown.show(asset) }
        adopt()
        apply()
        load()
    }

    /// The photo on show opens: at the ring, and after about a second inside, unless a touch keeps you out.
    /// With `inside`, and under Reduce Motion, it opens inside. Returns whether it did.
    @discardableResult func open(inside: Bool) -> Bool {
        cancelArrival()
        aim = nil
        flight = WideWorldFlight(inside: inside || reduceMotion)
        apply()
        updateActivity()
        guard !flight.goingIn else { return true }
        arrival = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled, let self else { return }
            self.arrival = nil
            guard self.active else { return }
            self.step(inside: true)
        }
        return false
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
            stopCoasting()
            finishFlight()
        }
        updateActivity()
    }

    /// The page left the screen: nothing moves and nothing loads until `resume`.
    func suspend() {
        setActive(false)
        shown.load?.cancel()
        shown.load = nil
    }

    func resume() {
        apply()
        load()
    }

    private func adopt() {
        guard let asset = shown.asset else { return }
        let look = looks[asset.id]
        moved = look != nil
        phoneTurn = 0
        aim = nil
        slow = WideWorldSlowTurn()
        zoomGoal = nil
        zoom = 1
        turning = WideWorldTurning(limit: shown.wall.yawLimit(aspect: aspect), followsPitch: shown.wall.isSphere,
                                   yaw: look?.yaw ?? 0, pitch: look?.pitch ?? 0)
        limitTurning()
        strip?.setPicture(shown.picture)
    }

    private func limitTurning() {
        turning.setLimit(shown.wall.yawLimit(aspect: aspect, zoom: zoom),
                         pitch: shown.wall.pitchLimit(aspect: aspect, zoom: zoom) ?? 0)
    }

    private var zoomRange: ClosedRange<Double> { shown.wall.zoomRange(aspect: aspect) }

    private func setZoom(_ new: Double) {
        zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, new))
        limitTurning()
    }

    private func remember() {
        guard let id = shown.asset?.id, moved || turning.yaw != 0 else { return }
        looks[id] = (turning.yaw, turning.pitch)
    }

    // MARK: Pictures

    private func load() {
        guard let asset = shown.asset, let pipeline, let client else { return }
        // The best there is at once, so the wall is never blank.
        if shown.picture == nil, let image = WideWorldImages.cached(asset, pipeline: pipeline) {
            shown.set(image)
            arrived()
        }
        guard shown.load == nil else { return }
        let neededHeight = size.height * (stage?.traitCollection.displayScale ?? 3)
        shown.load = Task { [weak self] in
            // A late picture must never land on another place's wall.
            @MainActor func put(_ image: UIImage) {
                guard !Task.isCancelled, let self, self.shown.asset?.id == asset.id, self.shown.originalID != asset.id else { return }
                self.shown.set(image)
                self.arrived()
            }
            if asset.isPhotoSphere {
                guard self?.shown.originalID != asset.id else { return }
                // The original says how much of the sphere the photo covers, so it is what a 360° photo ends on.
                async let original = SphereImage.load(assetID: asset.id, client: client)
                if let preview = try? await pipeline.image(asset.id, .preview, maxPixel: WideWorldImages.maxPixel) {
                    put(preview)
                }
                if let sphere = await original, !Task.isCancelled, let self, self.shown.asset?.id == asset.id {
                    self.shown.set(sphere, assetID: asset.id)
                    self.arrived()
                }
            } else {
                await WideWorldImages.load(asset, pipeline: pipeline, neededHeight: neededHeight) { put($0) }
            }
        }
    }

    private func arrived() {
        // A 360° photo's own start view, if nobody has looked around yet.
        if flight.isInside, !moved, shown.originalID != nil, let start = shown.initialView {
            turning.look(yaw: start.yaw, pitch: start.pitch)
        } else if flight.goingIn, !flight.isSettled, aim == nil {
            aimAtStart()
        }
        strip?.setPicture(shown.picture)
        apply()
    }

    // MARK: The views

    func attach(_ stage: WideWorldStageView) {
        self.stage = stage
        if !isLent { stage.addSubview(shown) }
        layout()
    }

    func attach(_ strip: WideWorldStripView) {
        self.strip = strip
        strip.setPicture(shown.picture)
        apply()
    }

    /// The screen changed size or shape.
    func layout() {
        if !isLent { shown.frame = CGRect(origin: .zero, size: size) }
        limitTurning()
        apply()
    }

    private func apply() {
        if !isLent {
            shown.look(progress: flight.eased, yaw: turning.yaw, pitch: turning.pitch, zoom: zoom, size: size, ring: .page(size))
        }
        strip?.show(WideWorldStrip(wall: shown.wall, crop: shown.crop), yaw: turning.yaw,
                    horizontalFOV: shown.wall.horizontalFOV(aspect: aspect, zoom: zoom))
    }

    // MARK: Going to the shelf

    /// The view with the photo, for its way back to All places (`WideWorldJourney`), and how it looks now. Until
    /// `takeBack` the page is without it.
    func lend() -> (view: WideWorldPlaceView, look: WideWorldJourney.Look)? {
        guard shown.asset != nil, shown.picture != nil, !isLent else { return nil }
        cancelArrival()
        stopCoasting()
        isLent = true
        return (shown, .init(progress: flight.eased, yaw: turning.yaw, pitch: turning.pitch, zoom: zoom))
    }

    func takeBack() {
        guard isLent else { return }
        isLent = false
        stage?.addSubview(shown)
        layout()
    }

    /// Where the photo is on screen, for its flight to All photos. Nil unless you are standing still inside it:
    /// All photos then opens the usual way.
    func flightPose(assetID: String) -> PhotoFlightPose? {
        guard flight.isInside, shown.asset?.id == assetID, let picture = shown.picture else { return nil }
        return PhotoFlightPose(assetID: assetID, image: picture,
                               frame: shown.wall.flatFrame(yaw: turning.yaw, pitch: turning.pitch, zoom: zoom, size: size, crop: shown.crop))
    }

    // MARK: Stepping in and out

    func step(inside: Bool) {
        cancelArrival()
        guard flight.goingIn != inside else { return }
        stopCoasting()
        aim = nil
        if inside { aimAtStart() }
        zoomGoal = nil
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
        if !flight.goingIn { setZoom(1) }
        applyAim()
        apply()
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

    // MARK: The phone and the clock

    /// Motion runs only standing inside, on top and active; the display link only while something moves.
    private func updateActivity() {
        setMotion(active && followsPhone && !reduceMotion && flight.isInside)
        // Under Reduce Motion a step is a crossfade, not a movement.
        let wanted = (!flight.isSettled && !reduceMotion) || turning.isCoasting || slowTurning || zoomGoal != nil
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
            // On the way out the photo goes back to its size, little by little.
            if !flight.goingIn, zoom != 1 { setZoom(flight.isSettled ? 1 : 1 + (zoom - 1) * exp(-seconds * 5)) }
            applyAim()
        }
        if let goal = zoomGoal {
            let next = goal + (zoom - goal) * exp(-seconds * 12)
            let isThere = abs(next / goal - 1) < 0.005
            setZoom(isThere ? goal : next)
            if isThere { zoomGoal = nil }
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
        touchPinched = false
        cancelArrival()
        stopCoasting()
    }

    @objc func tapped() {
        guard !touchOnlyStopped, flight.isSettled else { return }
        if flight.isInside { onTap() } else { step(inside: true) }
    }

    /// Inside, pinching brings the photo closer or farther, as in the Viewer, and it stays there. From the farthest,
    /// a new pinch in steps out.
    /// At the ring, pinching out steps inside.
    @objc func doubleTapped() {
        guard !touchOnlyStopped, flight.isSettled else { return }
        guard flight.isInside else { return step(inside: true) }
        let goal = abs(zoom - 1) > 0.05 ? 1 : 2.5
        if reduceMotion {
            setZoom(goal)
            apply()
        } else {
            zoomGoal = goal
        }
        updateActivity()
    }

    @objc func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            touchPinched = true
            pinchStepped = false
            zoomAtPinch = zoom
            zoomGoal = nil
            dragging = true
        case .changed where !pinchStepped:
            if !flight.goingIn {
                guard gesture.scale > 1.18 else { return }
                pinchStepped = true
                step(inside: true)
            } else if zoomAtPinch < zoomRange.lowerBound * 1.05, gesture.scale < 0.75 {
                pinchStepped = true
                step(inside: false)
            } else {
                setZoom(zoomAtPinch * gesture.scale)
                apply()
            }
        case .ended, .cancelled, .failed:
            dragging = false
        default:
            break
        }
        updateActivity()
    }

    /// Inside, the finger looks in every direction there is more to see; at the ring it only turns.
    @objc func panned(_ gesture: UIPanGestureRecognizer) {
        guard let stage else { return }
        let translation = gesture.translation(in: stage)
        gesture.setTranslation(.zero, in: stage)
        // The pinch has the fingers, and `dragging`, until they are all up.
        guard !touchPinched else { return }
        switch gesture.state {
        case .began, .changed:
            dragging = true
            stopCoasting()
            turning.drag(dx: translation.x, dy: flight.goingIn ? translation.y : 0, degreesPerPoint: degreesPerPoint)
            markMoved()
            apply()
        case .ended, .cancelled, .failed:
            dragging = false
            if gesture.state == .ended {
                let velocity = gesture.velocity(in: stage)
                turning.fling(vx: velocity.x, vy: flight.goingIn ? velocity.y : 0, degreesPerPoint: degreesPerPoint)
            }
        default:
            break
        }
        updateActivity()
    }

    private var degreesPerPoint: Double {
        guard flight.goingIn else { return Self.ringDegreesPerPoint }
        // In the middle of the screen, where a panorama's lens is narrow enough to count as even.
        return 2 * tan(shown.wall.verticalFOV(aspect: aspect, zoom: zoom) * .pi / 360) / size.height * 180 / .pi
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
        turning.turn(yaw: direction * shown.wall.horizontalFOV(aspect: aspect, zoom: zoom) * 2 / 3, pitch: 0)
        markMoved()
        apply()
    }

    /// The screen's left edge stays free for swiping back.
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture is UIPinchGestureRecognizer || gesture.location(in: nil).x > 24
    }

    /// The first finger of a pinch may already be dragging.
    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture.view === stage && other.view === stage
            && (gesture is UIPinchGestureRecognizer || other is UIPinchGestureRecognizer)
            && !(gesture is UITapGestureRecognizer || other is UITapGestureRecognizer)
    }
}

private extension UIView {
    /// Swiping back by dragging anywhere waits until this drag has given up.
    func takePriorityOverSwipeBack(_ pan: UIGestureRecognizer) {
        let controller = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
        controller?.navigationController?.interactiveContentPopGestureRecognizer?.require(toFail: pan)
    }
}

/// Holds the photo and takes the touches.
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
        let double = UITapGestureRecognizer(target: controller, action: #selector(WideWorldController.doubleTapped))
        double.numberOfTapsRequired = 2
        addGestureRecognizer(double)
        let tap = UITapGestureRecognizer(target: controller, action: #selector(WideWorldController.tapped))
        tap.require(toFail: double)
        addGestureRecognizer(tap)
        let pinch = UIPinchGestureRecognizer(target: controller, action: #selector(WideWorldController.pinched(_:)))
        pinch.delegate = controller
        addGestureRecognizer(pinch)
        controller.attach(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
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

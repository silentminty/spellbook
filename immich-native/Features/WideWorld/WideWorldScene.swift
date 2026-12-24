import SwiftUI
import SceneKit
import CoreMotion
import simd

/// Everything on the Wide world page that moves with the view: the scene, the finger, the phone's turn and the
/// strip's window. It is plain UIKit, so turning never redraws SwiftUI.
///
/// The photo is a wall around the origin (a part of a cylinder, or a sphere) and the camera stands in the
/// middle, apart from the wall, so it can also be moved outside.
@MainActor final class WideWorldController: NSObject, UIGestureRecognizerDelegate {
    private let scene = SCNScene()
    private let wallNode = SCNNode()
    private let cameraNode = SCNNode()
    private weak var view: WideWorldSCNView?
    private weak var strip: WideWorldStripView?

    private var wall = WideWorldWall(ratio: 4, isSphere: false)
    private var turning = WideWorldTurning()
    /// The picture on the wall, and for a 360° photo the part of the sphere it covers.
    private(set) var picture: UIImage?
    private var crop: SphereCrop?
    /// The 360° photo whose original is on the wall, so coming back to the page doesn't download it again.
    private(set) var originalID: String?
    /// Whether you have looked anywhere yourself; until then a 360° photo may set where it starts.
    private var moved = false
    private var phoneTurn = 0.0

    private var motionToken: SharedDeviceMotion.Token?
    private var orientation: UIInterfaceOrientation = .portrait
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    private var stoppedMomentum = false

    /// A tap on the photo.
    var onTap: () -> Void = {}
    /// The first drag, or the first real turn of the phone.
    var onTurned: () -> Void = {}

    override init() {
        super.init()
        scene.background.contents = UIColor(red: 6 / 255, green: 8 / 255, blue: 18 / 255, alpha: 1)
        let camera = SCNCamera()
        camera.zNear = 0.01
        camera.zFar = 50
        camera.projectionDirection = .vertical
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        scene.rootNode.addChildNode(wallNode)
    }

    // MARK: The photo

    /// Puts another photo's wall around the camera, looking at its middle. Its picture follows with `set`.
    func show(_ asset: Asset) {
        stopCoasting()
        wall = WideWorldWall(ratio: asset.ratio, isSphere: asset.isPhotoSphere)
        crop = wall.isSphere ? .estimate(ratio: asset.ratio) : nil
        picture = nil
        originalID = nil
        moved = false
        phoneTurn = 0
        turning = WideWorldTurning(limit: wall.yawLimit(aspect: aspect), followsPitch: wall.isSphere)
        wallNode.geometry = geometry()
        strip?.setPicture(nil)
        apply()
    }

    /// A panorama's picture, or a 360° photo's before its original has arrived.
    func set(_ image: UIImage) {
        picture = image
        wallNode.geometry?.firstMaterial?.diffuse.contents = image.cgImage ?? image
        strip?.setPicture(image)
        apply()
    }

    /// A 360° photo from its original, which says what it covers and where it starts.
    func set(_ sphere: SphereImage, assetID: String) {
        guard wall.isSphere else { return }
        originalID = assetID
        if crop != sphere.crop {
            crop = sphere.crop
            wallNode.geometry = geometry()
        }
        if !moved { turning.look(yaw: sphere.initialYaw ?? 0, pitch: sphere.initialPitch ?? 0) }
        set(UIImage(cgImage: sphere.image))
    }

    private func geometry() -> SCNGeometry {
        let geometry = if let height = wall.height {
            Self.cylinder(sweep: wall.sweep, height: height)
        } else {
            SphereMath.geometry(for: crop ?? .estimate(ratio: 2))
        }
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = false
        material.diffuse.contents = picture?.cgImage ?? UIColor(white: 0.1, alpha: 1)
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.minificationFilter = .linear
        material.diffuse.magnificationFilter = .linear
        material.diffuse.mipFilter = .linear
        geometry.materials = [material]
        return geometry
    }

    /// A part of a cylinder with radius 1, centered on -Z and seen from inside: u runs left to right and v = 0
    /// at the top, with triangles counter-clockwise from the middle.
    private static func cylinder(sweep: Double, height: Double) -> SCNGeometry {
        let columns = max(8, Int(sweep / (2.5 * .pi / 180)))
        var vertices: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for row in 0...1 {
            for column in 0...columns {
                let u = Double(column) / Double(columns)
                let angle = (u - 0.5) * sweep
                vertices.append(SCNVector3(Float(sin(angle)), Float((0.5 - Double(row)) * height), Float(-cos(angle))))
                uvs.append(CGPoint(x: u, y: Double(row)))
            }
        }
        var indices: [UInt32] = []
        for column in 0..<columns {
            let topLeft = UInt32(column), topRight = topLeft + 1
            let bottomLeft = topLeft + UInt32(columns + 1), bottomRight = bottomLeft + 1
            indices += [topLeft, bottomLeft, topRight, topRight, bottomLeft, bottomRight]
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    // MARK: The views

    func attach(_ view: WideWorldSCNView) {
        self.view = view
        view.scene = scene
        view.pointOfView = cameraNode
        layout()
    }

    func attach(_ strip: WideWorldStripView) {
        self.strip = strip
        strip.setPicture(picture)
        apply()
    }

    /// The screen changed size or shape.
    func layout() {
        turning.setLimit(wall.yawLimit(aspect: aspect))
        apply()
    }

    private var aspect: Double {
        guard let size = view?.bounds.size, size.width > 0, size.height > 0 else { return 390.0 / 844 }
        return size.width / size.height
    }

    private var degreesPerPoint: Double {
        guard let height = view?.bounds.height, height > 0 else { return 0 }
        let fov = wall.verticalFOV(aspect: aspect)
        // In the middle of the screen, where a panorama's lens is narrow enough to count as even.
        return 2 * tan(fov * .pi / 360) / height * 180 / .pi
    }

    private func apply() {
        cameraNode.camera?.fieldOfView = wall.verticalFOV(aspect: aspect)
        let m = SphereMath.view(yaw: turning.yaw, pitch: turning.pitch)
        cameraNode.simdOrientation = simd_quatf(simd_float3x3(columns: (
            SIMD3(Float(m[0][0]), Float(m[0][1]), Float(m[0][2])),
            SIMD3(Float(m[1][0]), Float(m[1][1]), Float(m[1][2])),
            SIMD3(Float(m[2][0]), Float(m[2][1]), Float(m[2][2])))))
        strip?.show(WideWorldStrip(wall: wall, crop: crop), yaw: turning.yaw,
                    horizontalFOV: wall.horizontalFOV(aspect: aspect))
    }

    /// Where the photo is on screen, for its flight to All photos.
    func flightPose(assetID: String) -> PhotoFlightPose? {
        guard let picture, let size = view?.bounds.size else { return nil }
        return PhotoFlightPose(assetID: assetID, image: picture,
                               frame: wall.flatFrame(yaw: turning.yaw, pitch: turning.pitch, size: size, crop: crop))
    }

    // MARK: The phone

    /// The view follows the phone while this is on. Turning it on starts again from the current view.
    func setMotion(_ on: Bool) {
        if on {
            guard motionToken == nil else { return }
            motionToken = SharedDeviceMotion.shared.start { [weak self] sample in self?.follow(sample.rotation) }
        } else {
            if let motionToken { SharedDeviceMotion.shared.stop(motionToken) }
            motionToken = nil
            turning.releasePhone()
            stopCoasting()
        }
    }

    private func follow(_ rotation: CMRotationMatrix) {
        let now = view?.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait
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
        onTurned()
    }

    // MARK: The finger

    /// A finger on the photo stops its momentum, and such a touch isn't a tap.
    func touchDown() {
        stoppedMomentum = turning.isCoasting
        stopCoasting()
    }

    @objc func tapped() {
        if !stoppedMomentum { onTap() }
    }

    @objc func panned(_ gesture: UIPanGestureRecognizer) {
        guard let view else { return }
        let translation = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        switch gesture.state {
        case .began, .changed:
            stopCoasting()
            turning.drag(dx: translation.x, dy: translation.y, degreesPerPoint: degreesPerPoint)
            markMoved()
            apply()
        case .ended:
            let velocity = gesture.velocity(in: view)
            turning.fling(vx: velocity.x, vy: velocity.y, degreesPerPoint: degreesPerPoint)
            startCoasting()
        default:
            break
        }
    }

    /// The window on the strip is dragged: it goes with the finger.
    @objc func stripPanned(_ gesture: UIPanGestureRecognizer) {
        guard let strip else { return }
        let dx = gesture.translation(in: strip).x
        gesture.setTranslation(.zero, in: strip)
        guard gesture.state == .began || gesture.state == .changed else { return }
        stopCoasting()
        turning.turn(yaw: WideWorldStrip(wall: wall, crop: crop).degrees(forDrag: dx, width: strip.pictureWidth), pitch: 0)
        markMoved()
        apply()
    }

    /// A step on the strip without a finger, for VoiceOver: two thirds of what is on screen.
    func step(_ direction: Double) {
        stopCoasting()
        turning.turn(yaw: direction * wall.horizontalFOV(aspect: aspect) * 2 / 3, pitch: 0)
        markMoved()
        apply()
    }

    /// The screen's left edge stays free for swiping back.
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture.location(in: nil).x > 24
    }

    private func startCoasting() {
        guard turning.isCoasting, link == nil else { return }
        lastFrame = nil
        link = CADisplayLink(target: self, selector: #selector(coast(_:)))
        link?.add(to: .main, forMode: .common)
    }

    func stopCoasting() {
        turning.stop()
        link?.invalidate()
        link = nil
    }

    @objc private func coast(_ link: CADisplayLink) {
        let seconds = lastFrame.map { link.timestamp - $0 } ?? link.duration
        lastFrame = link.timestamp
        turning.coast(seconds: seconds)
        apply()
        if !turning.isCoasting { stopCoasting() }
    }
}

private extension UIView {
    /// Swiping back by dragging anywhere waits until this drag has given up.
    func takePriorityOverSwipeBack(_ pan: UIGestureRecognizer) {
        let controller = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
        controller?.navigationController?.interactiveContentPopGestureRecognizer?.require(toFail: pan)
    }
}

final class WideWorldSCNView: SCNView {
    weak var controller: WideWorldController?
    private var pan: UIPanGestureRecognizer?

    func install(_ controller: WideWorldController) {
        self.controller = controller
        backgroundColor = .black
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        let pan = UIPanGestureRecognizer(target: controller, action: #selector(WideWorldController.panned(_:)))
        pan.delegate = controller
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        self.pan = pan
        addGestureRecognizer(UITapGestureRecognizer(target: controller, action: #selector(WideWorldController.tapped)))
        controller.attach(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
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

    func makeUIView(context: Context) -> WideWorldSCNView {
        let view = WideWorldSCNView()
        view.install(controller)
        return view
    }

    func updateUIView(_ view: WideWorldSCNView, context: Context) {}

    static func dismantleUIView(_ view: WideWorldSCNView, coordinator: ()) {
        view.controller?.setMotion(false)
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

    override func accessibilityIncrement() { controller?.step(1) }
    override func accessibilityDecrement() { controller?.step(-1) }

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

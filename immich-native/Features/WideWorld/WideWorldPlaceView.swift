import UIKit
import SceneKit
import Synchronization
import simd

/// One place of Wide world, on the page or as a little world on All places: its scene, its picture and the glow behind it.
///
/// The photo is a wall around the origin: a part of a cylinder, which for a 360° photo is the middle of it. The
/// camera stands in the middle, or outside looking at the ring. Seen from outside, the near side of the wall is
/// glass, and a 360° photo's whole sphere takes over around the cylinder as the camera reaches the middle.
final class WideWorldPlaceView: UIView {
    /// How far up and down the ring of a 360° photo reaches, in degrees.
    static let ringLatitude = 38.0

    private let sceneView = SCNView()
    private let glow = CAGradientLayer()
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let wallNode = SCNNode()
    private let glassNode = SCNNode()
    private let sphereNode = SCNNode()
    private let floorNode = SCNNode()
    private let figureNode = SCNNode()

    private var renderer: SCNRenderer?
    private let watch = DrawWatch()
    private var drawnBeforePicture = 0
    /// Whether the picture on the wall has been on screen.
    var hasDrawnPicture: Bool { picture != nil && drawnFrames > drawnBeforePicture }
    var drawnFrames: Int { watch.count.withLock { $0 } }

    /// Counts the frames SceneKit has drawn, on its own thread.
    private nonisolated final class DrawWatch: NSObject, SCNSceneRendererDelegate, Sendable {
        let count = Mutex(0)
        func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
            count.withLock { $0 += 1 }
        }
    }

    private(set) var asset: Asset?
    private(set) var wall = WideWorldWall(ratio: 4, isSphere: false)
    /// The picture on the wall, and for a 360° photo the part of the sphere it covers.
    private(set) var picture: UIImage?
    private(set) var crop: SphereCrop?
    /// The 360° photo whose original is on the wall, so it isn't downloaded again.
    private(set) var originalID: String?
    /// Where a 360° photo says to start looking.
    private(set) var initialView: (yaw: Double, pitch: Double)?
    var load: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        layer.addSublayer(glow)

        sceneView.backgroundColor = .clear
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 60
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(sceneView)

        scene.background.contents = UIColor.clear
        let camera = SCNCamera()
        cameraNode.camera = camera
        for node in [cameraNode, sphereNode, floorNode, wallNode, figureNode, glassNode] {
            scene.rootNode.addChildNode(node)
        }
        sphereNode.renderingOrder = -2
        floorNode.renderingOrder = -1
        figureNode.renderingOrder = 5
        glassNode.renderingOrder = 10
        sceneView.scene = scene
        sceneView.delegate = watch
        sceneView.pointOfView = cameraNode
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        sceneView.frame = bounds
    }

    // MARK: The photo

    /// Puts another photo's wall up, with no picture yet.
    func show(_ asset: Asset) {
        release()
        self.asset = asset
        wall = WideWorldWall(ratio: asset.ratio, isSphere: asset.isPhotoSphere)
        crop = wall.isSphere ? .estimate(ratio: asset.ratio) : nil
        build()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        Self.style(glow, for: asset)
        CATransaction.commit()
    }

    /// The glow behind a photo, in its color.
    static func style(_ glow: CAGradientLayer, for asset: Asset) {
        let color = asset.thumbhash.flatMap { Thumbhash.averageRGBA(base64: $0) }
        let tint = color.map { UIColor(red: $0.r, green: $0.g, blue: $0.b, alpha: 1) } ?? UIColor(white: 0.3, alpha: 1)
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.colors = [tint.cgColor, tint.withAlphaComponent(0.5).cgColor, tint.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.4, 1]
    }

    /// Around the ring's middle, a little wider than the ring.
    static func place(_ glow: CAGradientLayer, around ring: WideWorldCamera.Ring) {
        let width = ring.radius * 3.13, height = ring.radius * 3.44
        glow.frame = CGRect(x: ring.center.x - width / 2, y: ring.center.y - height / 2, width: width, height: height)
    }

    /// The scene as a picture of `pixels`, without the glow and without being on screen.
    func picture(of pixels: CGSize) -> UIImage? {
        let renderer = renderer ?? SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        self.renderer = renderer
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        return renderer.snapshot(atTime: 0, with: pixels, antialiasingMode: .multisampling4X)
    }

    /// Lets go of the photo and everything loaded for it.
    func release() {
        load?.cancel()
        load = nil
        asset = nil
        picture = nil
        crop = nil
        originalID = nil
        initialView = nil
        for node in [wallNode, glassNode, sphereNode, floorNode, figureNode] { node.geometry = nil }
    }

    /// A panorama's picture, or a 360° photo's before its original has arrived.
    func set(_ image: UIImage) {
        // The frame being drawn now may not have it yet.
        if picture == nil { drawnBeforePicture = drawnFrames + 1 }
        picture = image
        let contents = image.cgImage ?? image as Any
        for node in [wallNode, glassNode, sphereNode] { node.geometry?.firstMaterial?.diffuse.contents = contents }
    }

    /// A 360° photo from its original, which says what it covers and where it starts.
    func set(_ sphere: SphereImage, assetID: String) {
        guard wall.isSphere, asset?.id == assetID else { return }
        originalID = assetID
        initialView =
            sphere.initialYaw == nil && sphere.initialPitch == nil
            ? nil : (sphere.initialYaw ?? 0, sphere.initialPitch ?? 0)
        let rebuild = crop != sphere.crop
        crop = sphere.crop
        picture = UIImage(cgImage: sphere.image)
        if rebuild { build() } else if let picture { set(picture) }
    }

    private func build() {
        let height: Double
        let band: SCNGeometry
        if let panorama = wall.height {
            height = panorama
            band = Self.cylinder(from: -wall.sweep / 2, to: wall.sweep / 2, rows: [(height / 2, 0), (-height / 2, 1)])
            sphereNode.geometry = nil
        } else {
            let crop = crop ?? .estimate(ratio: 2)
            height = 2 * tan(Self.ringLatitude * .pi / 180)
            let top = min(Self.ringLatitude, crop.topLatitude), bottom = max(-Self.ringLatitude, crop.bottomLatitude)
            // Rows by latitude, so that from the middle the cylinder looks exactly like the sphere.
            let steps = 24
            let rows = (0...steps).map { step in
                let latitude = top + (min(top, bottom) - top) * Double(step) / Double(steps)
                return (
                    tan(latitude * .pi / 180),
                    (crop.topLatitude - latitude) / max(1e-6, crop.topLatitude - crop.bottomLatitude)
                )
            }
            band = Self.cylinder(from: crop.leftLongitude * .pi / 180, to: crop.rightLongitude * .pi / 180, rows: rows)
            let sphere = SphereMath.geometry(for: crop)
            sphere.materials = [material(cull: .back)]
            sphereNode.geometry = sphere
        }
        band.materials = [material(cull: .back)]
        wallNode.geometry = band
        // The same wall again, showing only its back: what you see of the near side from outside.
        let glass = band.copy() as! SCNGeometry
        let glassMaterial = material(cull: .front)
        glassMaterial.writesToDepthBuffer = false
        glass.materials = [glassMaterial]
        glassNode.geometry = glass

        let floor = SCNPlane(width: 3, height: 3)
        floor.materials = [Self.flat(Self.floorLight)]
        floorNode.geometry = floor
        floorNode.eulerAngles.x = -.pi / 2
        floorNode.position.y = Float(-height / 2 - 0.01)

        let tall = height / 4
        let figure = SCNPlane(width: tall * Self.figure.size.width / Self.figure.size.height, height: tall)
        figure.materials = [Self.flat(Self.figure)]
        figureNode.geometry = figure
        figureNode.position.y = Float(-height / 2 + tall / 2)
        let upright = SCNBillboardConstraint()
        upright.freeAxes = .Y
        figureNode.constraints = [upright]
    }

    private func material(cull: SCNCullMode) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.cullMode = cull
        material.diffuse.contents = picture?.cgImage ?? UIColor(white: 0.1, alpha: 1)
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.minificationFilter = .linear
        material.diffuse.magnificationFilter = .linear
        material.diffuse.mipFilter = .linear
        return material
    }

    private static func flat(_ image: UIImage) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.diffuse.contents = image
        return material
    }

    private static let floorLight: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256)).image {
        context in
        let warm = UIColor(red: 1, green: 236 / 255, blue: 206 / 255, alpha: 1)
        let gradient = CGGradient(
            colorsSpace: nil,
            colors: [
                warm.withAlphaComponent(0.34).cgColor,
                warm.withAlphaComponent(0.1).cgColor,
                warm.withAlphaComponent(0).cgColor,
            ] as CFArray,
            locations: [0, 0.62, 1])!
        let middle = CGPoint(x: 128, y: 128)
        context.cgContext.drawRadialGradient(
            gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 128,
            options: [])
    }

    /// A small white figure standing, with its shadow.
    private static let figure: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 110, height: 215)).image { _ in
        UIColor(white: 0, alpha: 0.35).setFill()
        UIBezierPath(ovalIn: CGRect(x: 5, y: 195, width: 100, height: 20)).fill()
        UIColor.white.setFill()
        UIBezierPath(ovalIn: CGRect(x: 34, y: 2, width: 42, height: 42)).fill()
        UIBezierPath(roundedRect: CGRect(x: 30, y: 50, width: 50, height: 76), cornerRadius: 23).fill()
        UIBezierPath(roundedRect: CGRect(x: 34, y: 110, width: 19, height: 94), cornerRadius: 9).fill()
        UIBezierPath(roundedRect: CGRect(x: 57, y: 110, width: 19, height: 94), cornerRadius: 9).fill()
    }

    /// A part of a cylinder with radius 1, seen from inside, between two angles (0 is straight ahead, -Z). `rows`
    /// run from the top down, each a height and the picture's v there. Triangles are counter-clockwise from the middle.
    private static func cylinder(from: Double, to: Double, rows: [(y: Double, v: Double)]) -> SCNGeometry {
        let columns = max(8, Int((to - from) / (2.5 * .pi / 180)))
        var vertices: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for row in rows {
            for column in 0...columns {
                let u = Double(column) / Double(columns)
                let angle = from + (to - from) * u
                vertices.append(SCNVector3(Float(sin(angle)), Float(row.y), Float(-cos(angle))))
                uvs.append(CGPoint(x: u, y: row.v))
            }
        }
        var indices: [UInt32] = []
        let stride = UInt32(columns + 1)
        for row in 0..<(rows.count - 1) {
            for column in 0..<columns {
                let topLeft = UInt32(row) * stride + UInt32(column), topRight = topLeft + 1
                let bottomLeft = topLeft + stride, bottomRight = bottomLeft + 1
                indices += [topLeft, bottomLeft, topRight, topRight, bottomLeft, bottomRight]
            }
        }
        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    // MARK: The camera

    /// Places the camera on the way from the ring (`progress` 0) to the middle (1), looking `yaw`, `pitch`. `zoom` is
    /// how much closer the photo has been brought, standing inside; `fov` replaces the usual field of view there.
    func look(
        progress: Double, yaw: Double, pitch: Double, zoom: Double = 1, fov: Double? = nil, size: CGSize,
        ring: WideWorldCamera.Ring
    ) {
        let aspect = size.height > 0 ? size.width / size.height : 390.0 / 844
        let pose = WideWorldCamera.pose(
            progress: progress, yaw: yaw, pitch: pitch,
            fov: fov ?? wall.verticalFOV(aspect: aspect, zoom: zoom), size: size, ring: ring)
        let p = pose.projection(aspect: aspect, near: 0.01, far: 50)
        cameraNode.camera?.projectionTransform = SCNMatrix4(
            simd_float4x4(
                SIMD4<Float>(p.columns.0), SIMD4<Float>(p.columns.1), SIMD4<Float>(p.columns.2),
                SIMD4<Float>(p.columns.3)))
        cameraNode.simdPosition = SIMD3(Float(pose.position.x), Float(pose.position.y), Float(pose.position.z))
        let m = SphereMath.view(yaw: pose.yaw, pitch: pose.pitch)
        cameraNode.simdOrientation = simd_quatf(
            simd_float3x3(
                columns: (
                    SIMD3(Float(m[0][0]), Float(m[0][1]), Float(m[0][2])),
                    SIMD3(Float(m[1][0]), Float(m[1][1]), Float(m[1][2])),
                    SIMD3(Float(m[2][0]), Float(m[2][1]), Float(m[2][2]))
                )))

        // Gone well before the camera reaches the near wall, so passing through it can't be seen.
        let outside = 1 - min(1, progress * 2.4)
        glassNode.opacity = 0.3 * outside
        floorNode.opacity = outside
        figureNode.opacity = outside
        for node in [glassNode, floorNode, figureNode] { node.isHidden = outside == 0 }
        // In the middle the sphere and the cylinder look the same, so the rest of the sphere can simply appear.
        let t = min(1, max(0, (progress - 0.6) / 0.4))
        sphereNode.opacity = t
        sphereNode.isHidden = t == 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        Self.place(glow, around: ring)
        glow.opacity = Float(0.5 * outside)
        CATransaction.commit()
    }
}

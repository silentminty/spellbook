import SwiftUI
import SceneKit
import CoreMotion
import ImageIO
import simd

/// Full-screen 360° viewer for equirectangular photo spheres.
///
/// The original file is read for its GPano crop (many phone spheres cover only
/// part of the sphere) and initial view; the image is mapped onto just that
/// part of an inside-out sphere. Drag to look around, pinch to zoom, and
/// optionally tilt the phone to look around (off by default).
struct PhotoSphereView: View {
    let asset: Asset
    let onDone: () -> Void

    @Environment(Session.self) private var session
    @AppStorage("viewer.sphereTilt") private var tiltOn = false
    @State private var sphere: SphereImage?
    @State private var failed = false
    @State private var showHint = true

    private var tiltAvailable: Bool { SharedDeviceMotion.shared.isAvailable }

    var body: some View {
        ZStack {
            Color.black
            if let sphere {
                SphereSceneView(sphere: sphere, tiltOn: tiltOn && tiltAvailable)
                    .accessibilityElement()
                    .accessibilityLabel("Photo sphere. Drag to look around, pinch to zoom.")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    .transition(.opacity)
            } else {
                AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .thumbnail, contentMode: .fit)
                    .blur(radius: 12)
                    .opacity(0.6)
                if failed {
                    PhotoChip {
                        Image(systemName: "exclamationmark.triangle"); Text("Couldn't load this sphere")
                    }
                } else {
                    ProgressView().tint(.white).controlSize(.large)
                }
            }
            VStack {
                HStack {
                    Button(action: onDone) {
                        Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(minHeight: 44)
                            .glassCapsule(fill: 0.14)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                    if tiltAvailable {
                        Button {
                            tiltOn.toggle(); Haptics.tick()
                        } label: {
                            Image(systemName: tiltOn ? "gyroscope" : "hand.draw")
                                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .glassCircle(fill: tiltOn ? 0.24 : 0.12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Tilt to look around")
                        .accessibilityValue(tiltOn ? "On" : "Off")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 54)
                Spacer()
                if showHint, sphere != nil {
                    PhotoChip {
                        Image(systemName: "rotate.3d")
                        Text(tiltOn ? "Drag or tilt to look around" : "Drag to look around · pinch to zoom")
                    }
                    .padding(.bottom, 48)
                    .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .animation(Motion.fade, value: sphere != nil)
        .accessibilityAction(.escape, onDone)
        .task(id: asset.id) { await load() }
        .task(id: sphere != nil) {
            guard sphere != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(Motion.fade) { showHint = false }
        }
    }

    private func load() async {
        if let loaded = await SphereImage.load(assetID: asset.id, client: session.client) {
            sphere = loaded
        } else {
            failed = true
        }
    }
}

// MARK: - Decoding

/// The part of the full panorama an image covers (GPano crop), in pixels of the full panorama.
nonisolated struct SphereCrop: Equatable, Sendable {
    var fullWidth: Int, fullHeight: Int
    var croppedWidth: Int, croppedHeight: Int
    var left: Int, top: Int

    var isValid: Bool {
        fullWidth > 0 && fullHeight > 0 && croppedWidth > 0 && croppedHeight > 0
            && left >= 0 && top >= 0 && left + croppedWidth <= fullWidth && top + croppedHeight <= fullHeight
    }

    /// Latitude (+90 = straight up) and longitude (0 = panorama center) of the covered band's edges.
    var topLatitude: Double { 90 - 180 * Double(top) / Double(fullHeight) }
    var bottomLatitude: Double { 90 - 180 * Double(top + croppedHeight) / Double(fullHeight) }
    var leftLongitude: Double { -180 + 360 * Double(left) / Double(fullWidth) }
    var rightLongitude: Double { -180 + 360 * Double(left + croppedWidth) / Double(fullWidth) }

    static func full(width: Int, height: Int) -> SphereCrop {
        SphereCrop(fullWidth: width, fullHeight: height, croppedWidth: width, croppedHeight: height, left: 0, top: 0)
    }

    /// From GPano tag values; missing full size = the image is the whole panorama,
    /// missing crop fields = not cropped. Nil when inconsistent.
    init?(tags: [String: String], imageWidth: Int, imageHeight: Int) {
        func value(_ key: String) -> Int? {
            guard let text = tags[key], let n = Double(text), n.isFinite, n >= 0, n <= 1_000_000 else { return nil }
            return Int(n.rounded())
        }
        let fw = value("FullPanoWidthPixels") ?? imageWidth
        let fh = value("FullPanoHeightPixels") ?? imageHeight
        self.init(
            fullWidth: fw, fullHeight: fh,
            croppedWidth: value("CroppedAreaImageWidthPixels") ?? fw,
            croppedHeight: value("CroppedAreaImageHeightPixels") ?? fh,
            left: value("CroppedAreaLeftPixels") ?? 0, top: value("CroppedAreaTopPixels") ?? 0)
        guard isValid else { return nil }
    }

    init(fullWidth: Int, fullHeight: Int, croppedWidth: Int, croppedHeight: Int, left: Int, top: Int) {
        self.fullWidth = fullWidth; self.fullHeight = fullHeight
        self.croppedWidth = croppedWidth; self.croppedHeight = croppedHeight
        self.left = left; self.top = top
    }
}

/// A decoded sphere: texture (downscaled to fit the GPU), its crop and initial view.
nonisolated struct SphereImage: @unchecked Sendable {
    let image: CGImage
    let crop: SphereCrop
    /// Initial view relative to the panorama center, when the file sets one.
    let initialYaw: Double?
    let initialPitch: Double?

    /// Full panorama scaled to at most this width (6144 × 3072 ≈ 75 MB as RGBA).
    static let maxFullPanoWidth = 6144

    private static let gpanoKeys = [
        "FullPanoWidthPixels", "FullPanoHeightPixels", "CroppedAreaImageWidthPixels",
        "CroppedAreaImageHeightPixels", "CroppedAreaLeftPixels", "CroppedAreaTopPixels",
        "InitialViewHeadingDegrees", "InitialViewPitchDegrees", "PoseHeadingDegrees",
    ]

    /// The original carries the GPano metadata; without download permission (or
    /// if it fails) the server's full-size image is shown as a whole sphere.
    @MainActor static func load(assetID id: String, client: ImmichClient) async -> SphereImage? {
        if let (file, _) = try? await client.download("/assets/\(id)/original") {
            let decoded = await Task.detached(priority: .userInitiated) { SphereImage.decode(url: file) }.value
            try? FileManager.default.removeItem(at: file)
            if let decoded { return decoded }
        }
        if let data = try? await client.data(
            client.thumbnailPath(id), query: [URLQueryItem(name: "size", value: ImageSize.fullsize.rawValue)]),
            let decoded = await Task.detached(priority: .userInitiated, operation: { SphereImage.decode(data: data) })
                .value
        {
            return decoded
        }
        return nil
    }

    static func decode(url: URL) -> SphereImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(decode(source:))
    }

    static func decode(data: Data) -> SphereImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(decode(source:))
    }

    private static func decode(source: CGImageSource) -> SphereImage? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            var width = props[kCGImagePropertyPixelWidth] as? Int,
            var height = props[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        if let o = props[kCGImagePropertyOrientation] as? Int, (5...8).contains(o) { swap(&width, &height) }
        let tags = gpanoTags(source)
        let crop = SphereCrop(tags: tags, imageWidth: width, imageHeight: height) ?? .full(width: width, height: height)
        let scale = min(1, Double(maxFullPanoWidth) / Double(max(1, crop.fullWidth)))
        let maxPixel = Int((Double(max(crop.croppedWidth, crop.croppedHeight)) * scale).rounded())
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixel),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // InitialViewHeadingDegrees is a compass heading; PoseHeadingDegrees is the heading of the
        // panorama center. Without the pose there is no reliable reference, so start at the center.
        var yaw: Double?
        if let h = tags["InitialViewHeadingDegrees"].flatMap(Double.init),
            let pose = tags["PoseHeadingDegrees"].flatMap(Double.init)
        {
            yaw = SphereMath.wrapYaw(h - pose)
        }
        let pitch = tags["InitialViewPitchDegrees"].flatMap(Double.init).map(SphereMath.clampPitch)
        return SphereImage(image: image, crop: crop, initialYaw: yaw, initialPitch: pitch)
    }

    private static func gpanoTags(_ source: CGImageSource) -> [String: String] {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else { return [:] }
        var tags: [String: String] = [:]
        for key in gpanoKeys {
            guard let tag = CGImageMetadataCopyTagWithPath(metadata, nil, "GPano:\(key)" as CFString),
                let value = CGImageMetadataTagCopyValue(tag)
            else { continue }
            tags[key] = String(describing: value)
        }
        return tags
    }
}

// MARK: - Math

/// Scene: +X right, +Y up, the camera looks down -Z. The panorama center faces -Z.
nonisolated enum SphereMath {
    static let minFOV = 30.0, maxFOV = 110.0, defaultFOV = 75.0
    /// Cap so a wide (landscape) screen doesn't stretch the edges.
    static let maxHorizontalFOV = 120.0
    static let maxPitch = 89.0

    static func wrapYaw(_ y: Double) -> Double {
        guard y.isFinite else { return 0 }
        var w = y.truncatingRemainder(dividingBy: 360)
        if w > 180 { w -= 360 }
        if w <= -180 { w += 360 }
        return w
    }

    static func clampPitch(_ p: Double) -> Double { p.isFinite ? min(maxPitch, max(-maxPitch, p)) : 0 }
    static func clampFOV(_ f: Double) -> Double { f.isFinite ? min(maxFOV, max(minFOV, f)) : defaultFOV }

    /// The vertical FOV to use: the requested one, reduced if the horizontal FOV would pass the cap.
    static func verticalFOV(requested: Double, aspect: Double) -> Double {
        let fov = clampFOV(requested)
        let horizontal = 2 * atan(tan(fov * .pi / 360) * aspect) * 180 / .pi
        guard aspect > 0, horizontal > maxHorizontalFOV else { return fov }
        return 2 * atan(tan(maxHorizontalFOV * .pi / 360) / aspect) * 180 / .pi
    }

    static func direction(longitude: Double, latitude: Double) -> SIMD3<Float> {
        let lon = longitude * .pi / 180, lat = latitude * .pi / 180
        return SIMD3(Float(sin(lon) * cos(lat)), Float(sin(lat)), Float(-cos(lon) * cos(lat)))
    }

    /// Camera-to-scene rotation for a yaw (positive turns right) and pitch (positive looks up).
    static func view(yaw: Double, pitch: Double) -> simd_double3x3 {
        let y = -yaw * .pi / 180, p = pitch * .pi / 180
        let aroundY = simd_double3x3(rows: [SIMD3(cos(y), 0, sin(y)), SIMD3(0, 1, 0), SIMD3(-sin(y), 0, cos(y))])
        let aroundX = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, cos(p), -sin(p)), SIMD3(0, sin(p), cos(p))])
        return aroundY * aroundX
    }

    static func yawPitch(of view: simd_double3x3) -> (yaw: Double, pitch: Double) {
        let f = simd_normalize(view * SIMD3(0, 0, -1))
        return (atan2(f.x, -f.z) * 180 / .pi, asin(min(1, max(-1, f.y))) * 180 / .pi)
    }

    /// Core Motion world (Z up) → scene (Y up, -Z forward).
    static let motionToScene = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, -1, 0)])

    static func interfaceToDevice(_ o: UIInterfaceOrientation) -> simd_double3x3 {
        switch o {
        case .landscapeLeft: simd_double3x3(rows: [SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)])
        case .landscapeRight: simd_double3x3(rows: [SIMD3(0, 1, 0), SIMD3(-1, 0, 0), SIMD3(0, 0, 1)])
        default: matrix_identity_double3x3
        }
    }

    /// Camera-to-scene rotation from the phone's attitude; the camera looks out of the back of the phone.
    static func gyroView(_ r: CMRotationMatrix, orientation: UIInterfaceOrientation) -> simd_double3x3 {
        // Core Motion's matrix maps reference → device; transpose for device → reference.
        let deviceToWorld = simd_double3x3(rows: [
            SIMD3(r.m11, r.m21, r.m31), SIMD3(r.m12, r.m22, r.m32), SIMD3(r.m13, r.m23, r.m33),
        ])
        return motionToScene * deviceToWorld * interfaceToDevice(orientation)
    }

    /// Inside-out sphere patch covering the crop: uv v = 0 at the image top, triangles
    /// counter-clockwise seen from inside.
    static func geometry(for crop: SphereCrop, radius: Float = 10, step: Double = 2.5) -> SCNGeometry {
        let cols = max(1, Int((abs(crop.rightLongitude - crop.leftLongitude) / step).rounded(.up)))
        let rows = max(1, Int((abs(crop.topLatitude - crop.bottomLatitude) / step).rounded(.up)))
        var positions: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        positions.reserveCapacity((rows + 1) * (cols + 1))
        uvs.reserveCapacity((rows + 1) * (cols + 1))
        for r in 0...rows {
            let v = Double(r) / Double(rows)
            let lat = crop.topLatitude + (crop.bottomLatitude - crop.topLatitude) * v
            for c in 0...cols {
                let u = Double(c) / Double(cols)
                let lon = crop.leftLongitude + (crop.rightLongitude - crop.leftLongitude) * u
                positions.append(direction(longitude: lon, latitude: lat) * radius)
                uvs.append(SIMD2(Float(u), Float(v)))
            }
        }
        var indices: [UInt32] = []
        indices.reserveCapacity(rows * cols * 6)
        let stride = UInt32(cols + 1)
        for r in 0..<rows {
            for c in 0..<cols {
                let tl = UInt32(r) * stride + UInt32(c), tr = tl + 1, bl = tl + stride, br = bl + 1
                indices += [tl, bl, tr, tr, bl, br]
            }
        }
        let vertexData = positions.flatMap { [$0.x, $0.y, $0.z] }.withUnsafeBufferPointer { Data(buffer: $0) }
        let uvData = uvs.flatMap { [$0.x, $0.y] }.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometry(
            sources: [
                SCNGeometrySource(
                    data: vertexData, semantic: .vertex, vectorCount: positions.count, usesFloatComponents: true,
                    componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
                SCNGeometrySource(
                    data: uvData, semantic: .texcoord, vectorCount: uvs.count, usesFloatComponents: true,
                    componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8),
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
}

// MARK: - SceneKit view

private struct SphereSceneView: UIViewRepresentable {
    let sphere: SphereImage
    let tiltOn: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> LayoutSCNView {
        let view = LayoutSCNView()
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        let c = context.coordinator
        c.install(in: view, sphere: sphere)
        view.addGestureRecognizer(UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:))))
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:))))
        view.onLayout = { [weak c] in c?.applyCamera() }
        c.setTilt(tiltOn)
        return view
    }

    func updateUIView(_ view: LayoutSCNView, context: Context) {
        context.coordinator.setTilt(tiltOn)
    }

    static func dismantleUIView(_ view: LayoutSCNView, coordinator: Coordinator) {
        coordinator.setTilt(false)
        view.scene = nil
    }

    final class LayoutSCNView: SCNView {
        var onLayout: (() -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }
    }

    @MainActor final class Coordinator: NSObject {
        private weak var view: LayoutSCNView?
        private let cameraNode = SCNNode()
        private var yaw = 0.0, pitch = 0.0, fov = SphereMath.defaultFOV
        private var current = SphereMath.view(yaw: 0, pitch: 0)
        private var pinchStartFOV = SphereMath.defaultFOV
        private var tilting = false
        private var motionToken: SharedDeviceMotion.Token?
        /// Gyro and view when tilting (re)started: the view follows the phone's turn since then.
        private var anchor: (gyro: simd_double3x3, view: simd_double3x3, orientation: UIInterfaceOrientation)?

        func install(in view: LayoutSCNView, sphere: SphereImage) {
            self.view = view
            let scene = SCNScene()
            scene.background.contents = UIColor(white: 0.08, alpha: 1)  // outside a partial sphere's band
            let geometry = SphereMath.geometry(for: sphere.crop)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.isDoubleSided = false
            m.diffuse.contents = sphere.image
            m.diffuse.wrapS = .clamp
            m.diffuse.wrapT = .clamp
            m.diffuse.minificationFilter = .linear
            m.diffuse.magnificationFilter = .linear
            m.diffuse.mipFilter = .linear
            geometry.materials = [m]
            scene.rootNode.addChildNode(SCNNode(geometry: geometry))

            let camera = SCNCamera()
            camera.zNear = 0.1
            camera.zFar = 50
            camera.projectionDirection = .vertical
            cameraNode.camera = camera
            scene.rootNode.addChildNode(cameraNode)
            view.scene = scene
            view.pointOfView = cameraNode

            if let y = sphere.initialYaw { yaw = y }
            if let p = sphere.initialPitch { pitch = p }
            current = SphereMath.view(yaw: yaw, pitch: pitch)
            applyCamera()
        }

        func applyCamera() {
            guard let view else { return }
            let aspect = view.bounds.height > 0 ? Double(view.bounds.width / view.bounds.height) : 1
            cameraNode.camera?.fieldOfView = SphereMath.verticalFOV(requested: fov, aspect: aspect)
            let m = current
            cameraNode.simdOrientation = simd_quatf(
                simd_float3x3(
                    columns: (
                        SIMD3(Float(m[0][0]), Float(m[0][1]), Float(m[0][2])),
                        SIMD3(Float(m[1][0]), Float(m[1][1]), Float(m[1][2])),
                        SIMD3(Float(m[2][0]), Float(m[2][1]), Float(m[2][2]))
                    )))
        }

        /// The picture follows the finger; one screen height is one vertical FOV,
        /// so dragging slows down as you zoom in.
        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view, view.bounds.height > 0 else { return }
            let t = g.translation(in: view)
            g.setTranslation(.zero, in: view)
            let perPoint = fov / Double(view.bounds.height)
            yaw = SphereMath.wrapYaw(yaw - Double(t.x) * perPoint)
            pitch = SphereMath.clampPitch(pitch + Double(t.y) * perPoint)
            current = SphereMath.view(yaw: yaw, pitch: pitch)
            anchor = nil  // tilt re-anchors at the dragged view
            applyCamera()
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { pinchStartFOV = fov }
            if g.scale > 0 { fov = SphereMath.clampFOV(pinchStartFOV / Double(g.scale)) }
            applyCamera()
        }

        func setTilt(_ on: Bool) {
            guard on != tilting else { return }
            tilting = on
            if on {
                anchor = nil
                // Gravity-referenced, no compass: only the turn since the anchor matters.
                motionToken = SharedDeviceMotion.shared.start { [weak self] sample in self?.apply(sample.rotation) }
                if motionToken == nil { tilting = false }
            } else {
                if let motionToken { SharedDeviceMotion.shared.stop(motionToken) }
                motionToken = nil
                anchor = nil
            }
        }

        private func apply(_ r: CMRotationMatrix) {
            let orientation = view?.window?.windowScene?.interfaceOrientation ?? .portrait
            let gyro = SphereMath.gyroView(r, orientation: orientation)
            if anchor == nil || anchor?.orientation != orientation { anchor = (gyro, current, orientation) }
            guard let a = anchor else { return }
            current = gyro * a.gyro.transpose * a.view
            let angles = SphereMath.yawPitch(of: current)
            yaw = angles.yaw
            pitch = angles.pitch
            applyCamera()
        }
    }
}

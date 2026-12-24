import UIKit

/// Owns the camera and animation clock. SwiftUI receives a heading at rest and one update
/// when the whole-earth button needs to appear or disappear.
final class AtlasScene: UIView, UIGestureRecognizerDelegate {
    private enum Flight {
        case turn(from: AtlasCamera, to: AtlasCamera, since: CFTimeInterval, duration: Double)
        case zoom(from: AtlasCamera, to: AtlasCamera, anchor: CGPoint, since: CFTimeInterval)
        case glide(velocity: CGPoint, since: CFTimeInterval)
    }

    private struct Cut {
        var level: Int?
        var fromLevel: Int?
        var since = 0.0

        mutating func update(_ newLevel: Int, time: Double, animate: Bool) {
            if let level, level != newLevel {
                fromLevel = animate && newLevel < level ? level : nil
                since = time
            }
            if !animate || time - since >= Atlas.splitDuration { fromLevel = nil }
            level = newLevel
        }
    }

    var onHeading: ((Atlas.Heading?) -> Void)?
    var onZoomed: ((Bool) -> Void)?
    var reduceMotion = false
    var voiceOver = false
    private(set) var isPad = false

    private let pipeline: ImagePipeline
    private let space = AtlasSpace()
    private let backdrop = AtlasBackdrop()
    private let field = AtlasLightField()
    private var appleMap: AtlasMap?
    private var library: Atlas.Library?
    private var revision: Int?
    private var camera = AtlasCamera()
    private var home = AtlasCamera()
    private var opened = false
    private var resetRequest = 0
    private var safeInsets = UIEdgeInsets.zero
    private var titleHeight: CGFloat = 0
    private var page: AtlasPage { AtlasPage(bounds: bounds, isPad: isPad) }
    private var barTop: CGFloat { bounds.maxY - safeInsets.bottom - DialStyle.height - 8 }

    private var landTask: Task<Void, Never>?
    private var headingTask: Task<Void, Never>?
    private var heading: Atlas.Heading?
    private var headingCurrent = false
    private var flight: Flight?
    private var displayLink: CADisplayLink?
    private var lastFrame = 0.0
    private var dirty = true
    private var zoomed = false
    private var lightCut = Cut()
    private var photoCut = Cut()
    private var nextPhotoUpdate = 0.0
    private var photos: [Atlas.RoundPhoto] = []
    private var markers: [Int: AtlasPhotoMarker] = [:]
    private var previousPinchPoint = CGPoint.zero
    private var worldAccessibility: WorldAccessibility?
    private var groupAccessibility: [UIAccessibilityElement] = []

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinchZoom(_:)))
    private lazy var wheel = UIPanGestureRecognizer(target: self, action: #selector(scrollZoom(_:)))

    init(pipeline: ImagePipeline) {
        self.pipeline = pipeline
        super.init(frame: .zero)
        backgroundColor = AtlasBackdrop.sky
        clipsToBounds = true
        backdrop.isUserInteractionEnabled = false
        backdrop.isOpaque = false
        space.isUserInteractionEnabled = false
        field.isUserInteractionEnabled = false
        addSubview(space)
        addSubview(backdrop)
        addSubview(field)

        pan.maximumNumberOfTouches = 1
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        for gesture in [pan, pinch, wheel, doubleTap] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(library: Atlas.Library?, revision: Int, isPad: Bool, insets: UIEdgeInsets,
                titleHeight: CGFloat, reduceMotion: Bool, voiceOver: Bool, reset: Int) {
        if self.isPad != isPad || safeInsets != insets || self.titleHeight != titleHeight {
            self.isPad = isPad
            safeInsets = insets
            self.titleHeight = titleHeight
            invalidate()
        }
        if self.reduceMotion != reduceMotion {
            self.reduceMotion = reduceMotion
            if reduceMotion {
                flight = nil
                lightCut = Cut()
                photoCut = Cut()
            }
            invalidate()
        }
        if self.voiceOver != voiceOver {
            self.voiceOver = voiceOver
            rebuildAccessibility()
        }
        if self.revision != revision {
            self.revision = revision
            self.library = library
            home = AtlasCamera(center: library?.openingCenter ?? camera.center)
            lightCut = Cut()
            photoCut = Cut()
            clearMarkers()
            startOpeningIfReady()
            invalidate()
        }
        if resetRequest != reset {
            resetRequest = reset
            flyHome()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stop()
        } else {
            landTask = Task { [weak self] in
                let land = await AtlasLand.bundled.value
                guard !Task.isCancelled, let self else { return }
                self.backdrop.land = land
                self.backdrop.setNeedsDisplay()
            }
            startOpeningIfReady()
            invalidate()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if backdrop.frame != bounds {
            backdrop.frame = bounds
            field.frame = bounds
            space.frame = bounds
            invalidate()
        }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        landTask?.cancel()
        headingTask?.cancel()
        headingTask = nil
        flight = nil
        clearMarkers()
        headingCurrent = false
        dirty = true
    }

    private func startOpeningIfReady() {
        guard !opened, window != nil, bounds.width > 0, let library else { return }
        opened = true
        guard let center = library.openingCenter else { return }
        home = AtlasCamera(center: center)
        if reduceMotion {
            crossfade(to: home)
        } else {
            camera = AtlasCamera(center: GeoPoint(lat: center.lat, lon: center.lon - 39))
            flight = .turn(from: camera, to: home, since: CACurrentMediaTime(), duration: 0.82)
        }
    }

    private func flyHome() {
        if reduceMotion {
            crossfade(to: home)
        } else {
            headingWillChange()
            flight = .turn(from: camera, to: home, since: CACurrentMediaTime(), duration: 0.78)
            invalidate()
        }
    }

    private var interacting: Bool {
        [pan, pinch, wheel].contains { $0.state == .began || $0.state == .changed }
    }

    private func invalidate() {
        dirty = true
        headingWillChange()
        wake()
    }

    private func wake() {
        guard window != nil, displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        let maximum = Float(window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        lastFrame = CACurrentMediaTime()
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        startOpeningIfReady()
        let now = link.timestamp
        if let flight {
            advance(flight, at: now)
            dirty = true
        }
        lastFrame = now
        let moving = interacting || flight != nil
        let splitting = lightCut.fromLevel != nil || photoCut.fromLevel != nil
        if dirty || splitting { render(at: now, moving: moving) }
        if !moving {
            settle()
            if lightCut.fromLevel == nil, photoCut.fromLevel == nil {
                link.invalidate()
                displayLink = nil
            }
        }
    }

    private func advance(_ flight: Flight, at time: Double) {
        switch flight {
        case let .turn(start, end, since, duration):
            let progress = (time - since) / duration
            camera = progress >= 1 ? end : AtlasPage.fly(from: start, to: end, progress: progress)
            if progress >= 1 { self.flight = nil }
        case let .zoom(start, end, anchor, since):
            let progress = (time - since) / 0.34
            let factor = pow(end.scale / start.scale, AtlasPage.smooth(progress))
            camera = progress >= 1 ? end : zoom(start, by: factor, from: anchor, to: anchor)
            if progress >= 1 { self.flight = nil }
        case let .glide(velocity, since):
            let elapsed = max(0, time - since)
            let decay = exp(-9 * elapsed)
            let dt = min(0.04, max(0, time - lastFrame))
            let end = CGPoint(x: page.origin.x + velocity.x * dt * decay,
                              y: page.origin.y + velocity.y * dt * decay)
            camera = camera.dragged(from: .zero, to: page.offset(end, at: camera.scale))
            if elapsed >= 0.45 { self.flight = nil }
        }
    }

    private func render(at time: Double, moving: Bool) {
        dirty = false
        let page = page
        camera = page.constrain(camera, mapFrame: bounds)
        space.display(page: page, camera: camera)
        // Fewer pixels while moving keep the frame rate up; the coast sharpens as soon as it rests.
        let pixels = moving ? min(1.5, traitCollection.displayScale) : traitCollection.displayScale
        if backdrop.contentScaleFactor != pixels { backdrop.contentScaleFactor = pixels }
        let covered = appleMap?.coversPage == true && camera.scale >= 7_000
        backdrop.isHidden = covered
        if !covered, backdrop.bounds.width > 0 &&
            (backdrop.camera != camera || backdrop.page.bounds != page.bounds ||
             backdrop.page.isPad != page.isPad || backdrop.moving != moving) {
            backdrop.page = page
            backdrop.camera = camera
            backdrop.moving = moving
            backdrop.setNeedsDisplay()
        }

        if camera.scale > AtlasCamera.mapStart, appleMap == nil {
            let map = AtlasMap(frame: bounds)
            insertSubview(map, aboveSubview: backdrop)
            appleMap = map
        }
        appleMap?.display(page: page, camera: camera, bottomInset: max(0, bounds.maxY - barTop + 8))

        let nowZoomed = camera.scale > AtlasCamera.wholeEarthScale * 1.01
        if zoomed != nowZoomed {
            zoomed = nowZoomed
            Task { [weak self] in
                guard let self, self.zoomed == nowZoomed else { return }
                self.onZoomed?(nowZoomed)
            }
        }

        guard let library else {
            field.dots = []
            field.render()
            return
        }

        let magnification = page.magnification(at: camera.scale)
        lightCut.update(Atlas.level(at: camera.scale, spacing: Atlas.lightSpacing / magnification),
                        time: time, animate: !reduceMotion)
        photoCut.update(Atlas.level(at: camera.scale, spacing: Atlas.photoSpacing / magnification),
                        time: time, animate: !reduceMotion)
        let margin = AtlasPage.lightMargin(libraryCount: library.count, scale: camera.scale)
        let lights = library.visible(camera: camera, in: page.viewport(at: camera.scale, margin: margin),
                                     spacing: Atlas.lightSpacing / magnification)
        let projection = camera.projection
        let mapOpacity = AtlasPage.mapOpacity(at: camera.scale)
        let attributionTop = barTop - 8 - AtlasMap.attributionHeight
        let growth = Atlas.lightGrowth(at: camera.scale)
        field.dots = lights.map { light in
            let offset = position(of: light, in: library, projection: projection, cut: lightCut, time: time)
            let point = page.point(offset, at: camera.scale)
            // Lights fade around Apple's label so it stays readable.
            let mapFade = mapOpacity * AtlasPage.smooth((point.y - attributionTop + 8) / 16)
                * AtlasPage.smooth((barTop - point.y) / 16) * AtlasPage.smooth((AtlasMap.attributionWidth + 16 - point.x) / 16)
            return AtlasLightField.Dot(point: point, diameter: light.diameter(growth: growth),
                                       opacity: light.opacity * (1 - mapFade))
        }
        field.render()

        if time >= nextPhotoUpdate || (!moving && !headingCurrent) {
            refreshPhotos(load: !moving)
            nextPhotoUpdate = time + 0.10
        }
        placePhotos(at: time)
    }

    private func position(of light: Atlas.Light, in library: Atlas.Library, projection: AtlasProjection,
                          cut: Cut, time: Double) -> CGPoint {
        guard let level = cut.fromLevel else { return light.position }
        let ancestor = library.groups[library.ancestor(of: light.id, at: level)]
        let start = projection.project(ancestor.point, vector: ancestor.vector)
        guard start.isVisible else { return light.position }
        let progress = AtlasPage.smooth((time - cut.since) / Atlas.splitDuration)
        return CGPoint(x: start.offset.x + (light.position.x - start.offset.x) * progress,
                       y: start.offset.y + (light.position.y - start.offset.y) * progress)
    }

    private func refreshPhotos(load: Bool) {
        guard let library else { return }
        let page = page
        photos = Atlas.roundPhotos(in: library, camera: camera, viewport: page.viewport(at: camera.scale, margin: 33),
                                   insideOneCity: heading?.isCity == true, magnification: page.magnification(at: camera.scale))
        let ids = Set(photos.map(\.id))
        for id in markers.keys.filter({ !ids.contains($0) }) {
            let marker = markers.removeValue(forKey: id)
            marker?.cancel()
            marker?.removeFromSuperview()
        }
        for photo in photos {
            let marker: AtlasPhotoMarker
            if let current = markers[photo.id] {
                marker = current
            } else {
                marker = AtlasPhotoMarker()
                addSubview(marker)
                markers[photo.id] = marker
            }
            marker.update(photo, inCity: heading?.isCity == true, pipeline: pipeline, load: load)
        }
    }

    private func placePhotos(at time: Double) {
        guard let library else { return }
        let projection = camera.projection
        let page = page
        let top = safeInsets.top + titleHeight + 12
        let bottom = barTop - (AtlasMap.attributionHeight + 8) * AtlasPage.mapOpacity(at: camera.scale)
        var occupied: [(point: CGPoint, radius: Double)] = []
        for photo in photos {
            guard let marker = markers[photo.id] else { continue }
            let group = library.groups[photo.id]
            let projected = projection.project(group.point, vector: group.vector)
            let light = Atlas.Light(id: photo.id, position: projected.offset, opacity: projected.opacity, count: photo.light.count)
            let offset = position(of: light, in: library, projection: projection, cut: photoCut, time: time)
            let point = page.point(offset, at: camera.scale)
            let radius = photo.diameter / 2
            marker.frame = CGRect(x: point.x - radius, y: point.y - radius, width: photo.diameter, height: photo.diameter)
            let lowerEdge = point.y + radius + (photo.label == nil ? 0 : heading?.isCity == true ? 18 : 34)
            let fade = min(AtlasPage.smooth((point.y + radius - top) / (2 * radius)),
                           AtlasPage.smooth((bottom + radius - lowerEdge) / (2 * radius)))
            let overlaps = occupied.contains { hypot(point.x - $0.point.x, point.y - $0.point.y) < radius + $0.radius }
            marker.alpha = overlaps ? 0 : projected.opacity * fade
            if marker.alpha > 0.01 { occupied.append((point, radius)) }
        }
    }

    private func clearMarkers() {
        nextPhotoUpdate = 0
        photos = []
        for marker in markers.values {
            marker.cancel()
            marker.removeFromSuperview()
        }
        markers.removeAll(keepingCapacity: true)
    }

    private func headingWillChange() {
        headingTask?.cancel()
        headingTask = nil
        headingCurrent = false
    }

    private func settle() {
        guard !headingCurrent else { return }
        headingCurrent = true
        refreshPhotos(load: true)
        placePhotos(at: CACurrentMediaTime())
        rebuildAccessibility()
        guard let library else {
            heading = nil
            onHeading?(nil)
            return
        }

        let camera = camera
        let viewport = page.viewport(at: camera.scale)
        let spacing = Atlas.lightSpacing / page.magnification(at: camera.scale)
        headingTask = Task { [weak self] in
            guard let heading = try? await Self.settledHeading(library: library, camera: camera, viewport: viewport, spacing: spacing),
                  !Task.isCancelled, let self else { return }
            self.heading = heading
            self.onHeading?(heading)
            self.refreshPhotos(load: true)
            self.placePhotos(at: CACurrentMediaTime())
            self.rebuildAccessibility()
        }
    }

    @concurrent nonisolated private static func settledHeading(
        library: Atlas.Library, camera: AtlasCamera, viewport: CGRect, spacing: Double
    ) async throws -> Atlas.Heading {
        try Task.checkCancellation()
        let lights = library.visible(camera: camera, in: viewport, spacing: spacing)
        return try await Atlas.heading(in: library, visible: lights, at: camera.scale)
    }

    private func zoom(_ camera: AtlasCamera, by factor: Double, from start: CGPoint, to end: CGPoint) -> AtlasCamera {
        let scale = AtlasCamera(center: camera.center, scale: camera.scale * factor).scale
        let target = camera.zoomed(by: factor, from: page.offset(start, at: camera.scale), to: page.offset(end, at: scale))
        return page.constrain(target, mapFrame: bounds)
    }

    private func crossfade(to camera: AtlasCamera) {
        flight = nil
        headingWillChange()
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.camera = camera
            self.nextPhotoUpdate = 0
            self.render(at: CACurrentMediaTime(), moving: false)
        }
        wake()
    }

    fileprivate func stepZoom(by factor: Double, at point: CGPoint? = nil) {
        let point = point ?? page.origin
        let target = zoom(camera, by: factor, from: point, to: point)
        guard target != camera else { return }
        if reduceMotion {
            crossfade(to: target)
        } else {
            headingWillChange()
            flight = .zoom(from: camera, to: target, anchor: point, since: CACurrentMediaTime())
            invalidate()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let appleMap, let view = touch.view else { return true }
        return !view.isDescendant(of: appleMap)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        (gestureRecognizer === pinch && otherGestureRecognizer === pan) ||
        (gestureRecognizer === pan && otherGestureRecognizer === pinch)
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            flight = nil
            invalidate()
        case .changed:
            defer { gesture.setTranslation(.zero, in: self) }
            guard pinch.state != .began, pinch.state != .changed else { return }
            let point = gesture.location(in: self)
            let delta = gesture.translation(in: self)
            let start = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
            camera = zoom(camera, by: 1, from: start, to: point)
            invalidate()
        case .ended:
            let speed = gesture.velocity(in: self)
            if !reduceMotion, !interacting, hypot(speed.x, speed.y) > 100 {
                let length = hypot(speed.x, speed.y)
                let cap = min(1, 1450 / length)
                flight = .glide(velocity: CGPoint(x: speed.x * cap, y: speed.y * cap), since: CACurrentMediaTime())
            }
            invalidate()
        default:
            invalidate()
        }
    }

    @objc private func pinchZoom(_ gesture: UIPinchGestureRecognizer) {
        let point = gesture.location(in: self)
        switch gesture.state {
        case .began:
            flight = nil
            previousPinchPoint = point
            gesture.scale = 1
        case .changed:
            camera = zoom(camera, by: gesture.scale, from: previousPinchPoint, to: point)
            previousPinchPoint = point
            gesture.scale = 1
        default: break
        }
        invalidate()
    }

    @objc private func scrollZoom(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began || gesture.state == .changed {
            flight = nil
            let stored = gesture.location(in: self)
            let point = bounds.contains(stored) && stored != .zero ? stored : page.origin
            let delta = gesture.translation(in: self).y
            camera = zoom(camera, by: exp(-delta / 180), from: point, to: point)
            gesture.setTranslation(.zero, in: self)
        }
        invalidate()
    }

    @objc private func doubleTapZoom(_ gesture: UITapGestureRecognizer) {
        stepZoom(by: 2.6, at: gesture.location(in: self))
    }

    private func rebuildAccessibility() {
        guard voiceOver else {
            accessibilityElements = nil
            return
        }
        if worldAccessibility == nil { worldAccessibility = WorldAccessibility(scene: self) }
        guard let world = worldAccessibility else { return }
        if let library {
            world.accessibilityLabel = "Earth, \(Atlas.photoCount(library.count)) in \(Atlas.countryCount(library.coverage.countries.count))"
        } else {
            world.accessibilityLabel = "Earth"
        }
        world.accessibilityFrameInContainerSpace = bounds.insetBy(dx: 10, dy: min(bounds.height / 4, 115))
        let oldElements = Dictionary(uniqueKeysWithValues: groupAccessibility.compactMap { element in
            element.accessibilityIdentifier.map { ($0, element) }
        })
        groupAccessibility = photos.compactMap { photo -> UIAccessibilityElement? in
            guard let marker = markers[photo.id], marker.alpha > 0.01, bounds.intersects(marker.frame) else { return nil }
            let id = String(photo.id)
            let element = oldElements[id] ?? UIAccessibilityElement(accessibilityContainer: self)
            let place = Atlas.Place(photo.asset)
            element.accessibilityLabel = "\(place.city ?? place.country ?? "somewhere"), \(Atlas.photoCount(photo.light.count))"
            element.accessibilityIdentifier = id
            element.accessibilityTraits = .button
            element.accessibilityFrameInContainerSpace = marker.frame.insetBy(dx: min(0, (marker.frame.width - 44) / 2),
                                                                               dy: min(0, (marker.frame.height - 44) / 2))
            return element
        }
        var elements: [Any] = [world]
        elements.append(contentsOf: groupAccessibility)
        if let appleMap { elements.append(appleMap) }
        accessibilityElements = elements
    }

    private final class WorldAccessibility: UIAccessibilityElement {
        weak var scene: AtlasScene?

        init(scene: AtlasScene) {
            self.scene = scene
            super.init(accessibilityContainer: scene)
            accessibilityTraits = .adjustable
        }

        override func accessibilityIncrement() { scene?.stepZoom(by: 2) }
        override func accessibilityDecrement() { scene?.stepZoom(by: 0.5) }
    }
}

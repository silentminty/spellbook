import UIKit

/// Owns the camera and animation clock. SwiftUI receives a heading at rest and one update
/// when the whole-earth button needs to appear or disappear.
final class AtlasScene: UIView, UIGestureRecognizerDelegate {
    private enum Flight {
        case turn(from: AtlasCamera, to: AtlasCamera, since: CFTimeInterval, duration: Double)
        case zoom(from: AtlasCamera, to: AtlasCamera, anchor: CGPoint, since: CFTimeInterval)
        case glide(velocity: CGPoint, since: CFTimeInterval)
        /// Down to where a photo was taken.
        case approach(from: AtlasCamera, to: AtlasCamera, since: CFTimeInterval)
    }

    private struct Framing {
        let from: CGPoint
        let to: CGPoint
        let since: CFTimeInterval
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

    struct Marker: Equatable {
        let assetID: String
        let isPhoto: Bool
    }

    struct TappedGroup {
        let id: Int
        let marker: Marker
        let library: Atlas.Library
        let revision: Int
        let level: Int
        let frame: CGRect

        var title: String { Atlas.groupName(library.groups[id].places) }

        func openArea() async throws -> Atlas.Library.OpenArea {
            try await library.openArea(for: id, anchorID: marker.assetID, level: level)
        }
    }

    var onHeading: ((Atlas.Heading?, Int) -> Void)?
    var onTapGroup: ((TappedGroup) -> Void)?
    var onTapEmpty: (() -> Void)?
    var onZoomed: ((Bool) -> Void)?
    var reduceMotion = false
    var voiceOver = false
    private(set) var isPad = false

    private let pipeline: ImagePipeline
    private let space = AtlasSpace()
    private let backdrop = AtlasBackdrop()
    private let field = AtlasLightField()
    private let selectionRing = UIView()
    private var selected: Marker?
    private var panelWidth: CGFloat = 0
    private var peopleLift: CGFloat = 0
    private var hitLights: [Atlas.Light] = []
    private var previewedGroup: TappedGroup?
    private var pageOffset = CGPoint.zero
    private var framing: Framing?
    private var appleMap: AtlasMap?
    private var library: Atlas.Library?
    private var revision: Int?
    private var camera = AtlasCamera()
    private var homeCenter: GeoPoint?
    private var opened = false
    /// The photo's place the page has yet to fly to.
    private var destination: AtlasSpot?
    /// The photo the page flew to. A ring marks its spot until the map is moved.
    private var arrivedAt: String?
    private static let approachDuration = 1.2
    /// The page grows out of the spell's button first (`SpellPassage`).
    private static let approachDelay = 0.55
    private var active = true
    var savedCamera: AtlasCamera? { opened ? camera : nil }
    private var resetRequest = 0
    private var safeInsets = UIEdgeInsets.zero
    private var titleHeight: CGFloat = 0
    private var page: AtlasPage { AtlasPage(bounds: bounds, isPad: isPad, offset: pageOffset) }
    private var barTop: CGFloat { bounds.maxY - safeInsets.bottom - DialStyle.height - 8 }
    private var attributionBottom: CGFloat { max(safeInsets.top + AtlasMap.attributionHeight, barTop - 8 - peopleLift) }
    private var attributionTop: CGFloat { attributionBottom - AtlasMap.attributionHeight }
    private var exposedMap: CGRect {
        CGRect(
            x: safeInsets.left, y: safeInsets.top,
            width: max(0, bounds.width - safeInsets.left - safeInsets.right - panelWidth),
            height: max(0, barTop - safeInsets.top))
    }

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
    private var pinchTouches = 0
    private var dragTouches = 0
    private var lastPinch = -Double.infinity
    /// A pinch stays active with one finger left, but only two fingers zoom.
    private var pinching: Bool { (pinch.state == .began || pinch.state == .changed) && pinch.numberOfTouches >= 2 }
    private var worldAccessibility: WorldAccessibility?
    private var groupAccessibility: [String: GroupAccessibility] = [:]

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinchZoom(_:)))
    private lazy var wheel = UIPanGestureRecognizer(target: self, action: #selector(scrollZoom(_:)))
    private lazy var tapPreview = UITapGestureRecognizer(target: self, action: #selector(previewTap(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapMap(_:)))
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapZoom(_:)))

    init(
        pipeline: ImagePipeline, openingPlace: GeoPoint? = nil, openingAt: AtlasSpot? = nil,
        restoring: AtlasCamera? = nil
    ) {
        self.pipeline = pipeline
        if let restoring {
            camera = restoring
            opened = true
        } else if let openingAt {
            camera = AtlasTileLayout.camera(at: openingAt.place)
            destination = openingAt
            opened = true
        } else if let openingPlace {
            camera = AtlasTileLayout.camera(at: openingPlace)
            opened = true
        }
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
        selectionRing.isUserInteractionEnabled = false
        selectionRing.isHidden = true
        selectionRing.layer.borderWidth = 2
        selectionRing.layer.borderColor = UIColor.white.cgColor
        selectionRing.layer.shadowColor = UIColor.black.cgColor
        selectionRing.layer.shadowOpacity = 0.55
        selectionRing.layer.shadowRadius = 4
        selectionRing.layer.shadowOffset = .zero
        addSubview(selectionRing)

        pan.maximumNumberOfTouches = 1
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        doubleTap.numberOfTapsRequired = 2
        // UIKit resolves the double tap. The independent preview lights the ring on the first tap.
        tap.require(toFail: doubleTap)
        for gesture in [pan, pinch, wheel, tapPreview, tap, doubleTap] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(
        library: Atlas.Library?, revision: Int, isPad: Bool, insets: UIEdgeInsets,
        titleHeight: CGFloat, reduceMotion: Bool, voiceOver: Bool, reset: Int, homeCenter: GeoPoint?,
        selected: Marker?, panelWidth: CGFloat, peopleLift: CGFloat
    ) {
        let selectionChanged = self.selected != selected
        let panelChanged = self.panelWidth != panelWidth || self.peopleLift != peopleLift
        let layoutChanged =
            self.isPad != isPad || safeInsets != insets || self.titleHeight != titleHeight || panelChanged
        if layoutChanged {
            self.panelWidth = panelWidth
            self.peopleLift = peopleLift
            self.isPad = isPad
            safeInsets = insets
            self.titleHeight = titleHeight
            invalidate()
        }
        if self.reduceMotion != reduceMotion {
            self.reduceMotion = reduceMotion
            if reduceMotion {
                if case let .approach(_, end, _) = flight { camera = end }
                flight = nil
                if let framing { pageOffset = framing.to }
                framing = nil
                lightCut = Cut()
                photoCut = Cut()
            }
            invalidate()
        }
        if self.voiceOver != voiceOver {
            self.voiceOver = voiceOver
            rebuildAccessibility()
        }
        self.homeCenter = homeCenter
        if self.revision != revision {
            self.revision = revision
            self.library = library
            heading = nil
            hitLights.removeAll(keepingCapacity: true)
            previewedGroup = nil
            lightCut = Cut()
            photoCut = Cut()
            clearMarkers()
            invalidate()
        }
        startOpeningIfReady()
        if selectionChanged || (layoutChanged && selected != nil) {
            self.selected = selected
            if panelWidth > 0 || pageOffset != .zero || framing != nil {
                if selectionChanged { flight = nil }
                frameSelection()
            }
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
            if panelWidth > 0 { frameSelection() }
            invalidate()
        }
    }

    func setActive(_ active: Bool) {
        guard self.active != active else { return }
        self.active = active
        if active { invalidate() } else { pause() }
    }

    func stop() {
        landTask?.cancel()
        pause()
    }

    private func pause() {
        displayLink?.invalidate()
        displayLink = nil
        headingTask?.cancel()
        headingTask = nil
        // Land where it was going, so the earth isn't left (or saved) partway through its turn.
        switch flight {
        case let .turn(_, end, _, _), let .zoom(_, end, _, _): camera = end
        case let .approach(_, end, _): camera = end
        case .glide, nil: break
        }
        flight = nil
        if let framing { pageOffset = framing.to }
        framing = nil
        previewedGroup = nil
        headingCurrent = false
        dirty = true
    }

    private func startOpeningIfReady() {
        if active, window != nil, bounds.width > 0, let spot = destination {
            destination = nil
            arrivedAt = spot.assetID
            let end = spot.camera(side: min(bounds.width, bounds.height))
            if reduceMotion {
                camera = end
            } else {
                flight = .approach(from: camera, to: end, since: CACurrentMediaTime() + Self.approachDelay)
            }
            invalidate()
        }
        guard active, !opened, window != nil, bounds.width > 0, let center = homeCenter else { return }
        opened = true
        let home = AtlasCamera(center: center)
        if reduceMotion {
            crossfade(to: home)
        } else {
            camera = AtlasCamera(center: GeoPoint(lat: center.lat, lon: center.lon - 39))
            flight = .turn(from: camera, to: home, since: CACurrentMediaTime(), duration: 0.82)
        }
    }

    private func flyHome() {
        opened = true
        arrivedAt = nil
        let home = AtlasCamera(center: homeCenter ?? camera.center)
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
        guard active, window != nil, displayLink == nil else { return }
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
        if let framing {
            let progress = (now - framing.since) / 0.30
            let t = AtlasPage.smooth(progress)
            pageOffset = CGPoint(
                x: framing.from.x + (framing.to.x - framing.from.x) * t,
                y: framing.from.y + (framing.to.y - framing.from.y) * t)
            if progress >= 1 { self.framing = nil }
            dirty = true
        }
        lastFrame = now
        let moving = interacting || flight != nil || framing != nil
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
        case let .approach(start, end, since):
            let progress = (time - since) / Self.approachDuration
            camera = progress >= 1 ? end : AtlasPage.approach(from: start, to: end, progress: progress)
            if progress >= 1 {
                self.flight = nil
                let appearing = CABasicAnimation(keyPath: "opacity")
                appearing.fromValue = 0
                appearing.duration = 0.25
                selectionRing.layer.add(appearing, forKey: "appearing")
            }
        case let .glide(velocity, since):
            let elapsed = max(0, time - since)
            let decay = exp(-9 * elapsed)
            let dt = min(0.04, max(0, time - lastFrame))
            let end = CGPoint(
                x: page.origin.x + velocity.x * dt * decay,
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
        if !covered,
            backdrop.bounds.width > 0
                && (backdrop.camera != camera || backdrop.page.bounds != page.bounds
                    || backdrop.page.origin != page.origin || backdrop.page.isPad != page.isPad
                    || backdrop.moving != moving)
        {
            backdrop.page = page
            backdrop.camera = camera
            backdrop.moving = moving
            backdrop.setNeedsDisplay()
        }

        // On the way down the map is made before the flight starts, where it can't cost frames.
        if camera.scale > AtlasCamera.mapStart || isApproaching, appleMap == nil {
            let map = AtlasMap(frame: bounds)
            insertSubview(map, aboveSubview: backdrop)
            appleMap = map
        }
        appleMap?.display(page: page, camera: camera, bottomInset: max(0, bounds.maxY - attributionBottom))

        let nowZoomed = camera.scale > AtlasCamera.wholeEarthScale * 1.01
        if zoomed != nowZoomed {
            zoomed = nowZoomed
            Task { [weak self] in
                guard let self, self.zoomed == nowZoomed else { return }
                self.onZoomed?(nowZoomed)
            }
        }

        guard let library else {
            hitLights.removeAll(keepingCapacity: true)
            selectionRing.isHidden = true
            field.dots = []
            field.render()
            return
        }

        let magnification = page.magnification(at: camera.scale)
        lightCut.update(
            Atlas.level(at: camera.scale, spacing: Atlas.lightSpacing / magnification),
            time: time, animate: !reduceMotion)
        photoCut.update(
            Atlas.level(at: camera.scale, spacing: Atlas.photoSpacing / magnification),
            time: time, animate: !reduceMotion)
        let margin = AtlasPage.lightMargin(libraryCount: library.count, scale: camera.scale)
        let lights = library.visible(
            camera: camera, in: page.viewport(at: camera.scale, margin: margin),
            spacing: Atlas.lightSpacing / magnification)
        let projection = camera.projection
        let mapOpacity = AtlasPage.mapOpacity(at: camera.scale)
        let attributionTop = self.attributionTop
        let hitBounds = exposedMap.insetBy(dx: -Atlas.hitRadius, dy: -Atlas.hitRadius)
        let growth = Atlas.lightGrowth(at: camera.scale)
        hitLights.removeAll(keepingCapacity: true)
        field.dots = lights.map { light in
            let offset = position(of: light, in: library, projection: projection, cut: lightCut, time: time)
            let point = page.point(offset, at: camera.scale)
            // Lights fade around Apple's label so it stays readable.
            let mapFade =
                mapOpacity * AtlasPage.smooth((point.y - attributionTop + 8) / 16)
                * AtlasPage.smooth((attributionBottom + 8 - point.y) / 16)
                * AtlasPage.smooth((AtlasMap.attributionWidth + 16 - point.x) / 16)
            let opacity = light.opacity * (1 - mapFade)
            if opacity > 0.01, hitBounds.contains(point) {
                hitLights.append(Atlas.Light(id: light.id, position: point, opacity: opacity, count: light.count))
            }
            return AtlasLightField.Dot(point: point, diameter: light.diameter(growth: growth), opacity: opacity)
        }
        field.render()

        if time >= nextPhotoUpdate || (!moving && !headingCurrent) {
            refreshPhotos(load: !moving)
            nextPhotoUpdate = time + 0.10
        }
        placePhotos(at: time)
        placeRing(at: time)
    }

    private func position(
        of light: Atlas.Light, in library: Atlas.Library, projection: AtlasProjection,
        cut: Cut, time: Double, atPhoto: Bool = false
    ) -> CGPoint {
        guard let level = cut.fromLevel else { return light.position }
        let ancestor = library.ancestor(of: light.id, at: level)
        let origin = atPhoto ? library.photoSpot(in: ancestor) : library.groups[ancestor]
        let start = projection.project(origin.point, vector: origin.vector)
        guard start.isVisible else { return light.position }
        let progress = AtlasPage.smooth((time - cut.since) / Atlas.splitDuration)
        return CGPoint(
            x: start.offset.x + (light.position.x - start.offset.x) * progress,
            y: start.offset.y + (light.position.y - start.offset.y) * progress)
    }

    private func refreshPhotos(load: Bool) {
        guard let library else { return }
        let page = page
        photos = Atlas.roundPhotos(
            in: library, camera: camera, viewport: page.viewport(at: camera.scale, margin: 33),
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
                insertSubview(marker, belowSubview: selectionRing)
                markers[photo.id] = marker
            }
            marker.update(
                photo, pipeline: pipeline,
                load: load && Atlas.roundPhotoOpacity(at: camera.scale) > 0)
        }
    }

    private func placePhotos(at time: Double) {
        guard let library else { return }
        let projection = camera.projection
        let page = page
        let top = safeInsets.top + titleHeight + 12
        let bottom = barTop - (barTop - attributionTop) * AtlasPage.mapOpacity(at: camera.scale)
        let zoomFade = Atlas.roundPhotoOpacity(at: camera.scale)
        var occupied: [(point: CGPoint, radius: Double)] = []
        for photo in photos {
            guard let marker = markers[photo.id] else { continue }
            let spot = library.photoSpot(in: photo.id)
            let projected = projection.project(spot.point, vector: spot.vector)
            let light = Atlas.Light(
                id: photo.id, position: projected.offset, opacity: projected.opacity, count: photo.light.count)
            let offset = position(
                of: light, in: library, projection: projection, cut: photoCut, time: time, atPhoto: true)
            let point = page.point(offset, at: camera.scale)
            let radius = photo.diameter / 2
            marker.frame = CGRect(
                x: point.x - radius, y: point.y - radius, width: photo.diameter, height: photo.diameter)
            let lowerEdge = point.y + radius + (photo.place == nil ? 0 : 18)
            let side = panelWidth == 0 ? 1 : AtlasPage.smooth((exposedMap.maxX + radius - point.x) / (2 * radius))
            let fade = min(
                AtlasPage.smooth((point.y + radius - top) / (2 * radius)),
                AtlasPage.smooth((bottom + radius - lowerEdge) / (2 * radius)), side)
            let overlaps = occupied.contains { hypot(point.x - $0.point.x, point.y - $0.point.y) < radius + $0.radius }
            marker.alpha = overlaps ? 0 : projected.opacity * fade * zoomFade
            if marker.alpha > 0.01 { occupied.append((point, radius)) }
        }
    }

    private var photoHits: [Atlas.PhotoHit] {
        photos.compactMap { photo in
            guard let marker = markers[photo.id], marker.alpha > 0.01,
                exposedMap.intersects(marker.frame)
            else { return nil }
            return Atlas.PhotoHit(
                light: Atlas.Light(
                    id: photo.id, position: marker.center,
                    opacity: marker.alpha, count: photo.light.count),
                radius: photo.diameter / 2)
        }
    }

    private func group(for marker: Marker, in library: Atlas.Library) -> Int? {
        let spacing = marker.isPhoto ? Atlas.photoSpacing : Atlas.lightSpacing
        return library.group(
            containing: marker.assetID, at: camera.scale,
            spacing: spacing / page.magnification(at: camera.scale))
    }

    private func frameSelection() {
        let unshifted = AtlasPage(bounds: bounds, isPad: isPad)
        let top = min(exposedMap.maxY, safeInsets.top + titleHeight)
        let bottom = max(top, barTop - (barTop - attributionTop) * AtlasPage.mapOpacity(at: camera.scale))
        let room = CGRect(x: exposedMap.minX, y: top, width: exposedMap.width, height: bottom - top)
        let offset = CGPoint(x: panelWidth > 0 ? room.midX - unshifted.origin.x : 0, y: 0)
        let endPage = AtlasPage(bounds: bounds, isPad: isPad, offset: offset)
        let target: AtlasCamera
        if panelWidth > 0, let selected, let library, let id = group(for: selected, in: library) {
            let place = selected.isPhoto ? library.photoSpot(in: id) : library.groups[id]
            target = endPage.camera(revealing: place.point, from: camera, in: room)
        } else {
            target = camera
        }
        guard target != camera || offset != (framing?.to ?? pageOffset) else { return }
        if reduceMotion {
            crossfade(to: target, offset: offset)
        } else {
            let time = CACurrentMediaTime()
            if framing?.to != offset { framing = Framing(from: pageOffset, to: offset, since: time) }
            if target != camera { flight = .turn(from: camera, to: target, since: time, duration: 0.30) }
        }
    }

    private var isApproaching: Bool { if case .approach = flight { true } else { false } }

    /// Around the round photo that holds the photo the page flew to, or else around its light.
    private var arrivalMarker: Marker? {
        guard let arrivedAt, !isApproaching, let library else { return nil }
        let photo = Marker(assetID: arrivedAt, isPhoto: true)
        let isShown = group(for: photo, in: library).flatMap { markers[$0] }.map { $0.alpha > 0.01 } ?? false
        return isShown ? photo : Marker(assetID: arrivedAt, isPhoto: false)
    }

    /// The person moves the map: whatever it was doing or showing by itself ends.
    private func takeOver() {
        previewedGroup = nil
        flight = nil
        arrivedAt = nil
    }

    private func placeRing(at time: Double) {
        guard let selected = previewedGroup?.marker ?? selected ?? arrivalMarker, let library,
            let id = group(for: selected, in: library)
        else {
            selectionRing.isHidden = true
            return
        }
        let group = library.groups[id]
        let place = selected.isPhoto ? library.photoSpot(in: id) : group
        let projected = camera.projection.project(place.point, vector: place.vector)
        let light = Atlas.Light(id: id, position: projected.offset, opacity: projected.opacity, count: group.count)
        let cut = selected.isPhoto ? photoCut : lightCut
        let offset = position(
            of: light, in: library, projection: camera.projection, cut: cut, time: time, atPhoto: selected.isPhoto)
        let marker = selected.isPhoto ? markers[id] : nil
        let circleVisible = (marker?.alpha ?? 0) > 0.01
        let point = (circleVisible ? marker?.center : nil) ?? page.point(offset, at: camera.scale)
        let diameter =
            (circleVisible ? marker?.bounds.width : nil) ?? max(24, min(60, light.diameter(at: camera.scale)))
        let ring = diameter + 6
        selectionRing.bounds = CGRect(x: 0, y: 0, width: ring, height: ring)
        selectionRing.center = point
        selectionRing.layer.cornerRadius = ring / 2
        selectionRing.isHidden = !projected.isVisible || !exposedMap.contains(point)
        selectionRing.alpha = projected.opacity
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
        guard let library, let revision else {
            heading = nil
            onHeading?(nil, revision ?? 0)
            return
        }

        let camera = camera
        let viewport =
            panelWidth == 0 ? page.viewport(at: camera.scale) : page.viewport(in: exposedMap, at: camera.scale)
        let spacing = Atlas.lightSpacing / page.magnification(at: camera.scale)
        headingTask = Task { [weak self] in
            guard
                let heading = try? await Self.settledHeading(
                    library: library, camera: camera, viewport: viewport, spacing: spacing),
                !Task.isCancelled, let self
            else { return }
            self.heading = heading
            self.onHeading?(heading, revision)
            self.refreshPhotos(load: true)
            self.placePhotos(at: CACurrentMediaTime())
            self.placeRing(at: CACurrentMediaTime())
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
        let target = camera.zoomed(
            by: factor, from: page.offset(start, at: camera.scale), to: page.offset(end, at: scale))
        return page.constrain(target, mapFrame: bounds)
    }

    private func crossfade(to camera: AtlasCamera, offset: CGPoint? = nil) {
        flight = nil
        if offset != nil { framing = nil }
        headingWillChange()
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.camera = camera
            if let offset { self.pageOffset = offset }
            self.nextPhotoUpdate = 0
            self.render(at: CACurrentMediaTime(), moving: false)
        }
        wake()
    }

    fileprivate func stepZoom(by factor: Double, at point: CGPoint? = nil) {
        let point = point ?? page.origin
        let target = zoom(camera, by: factor, from: point, to: point)
        guard target != camera else { return }
        arrivedAt = nil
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

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        (gestureRecognizer === tapPreview && (otherGestureRecognizer === tap || otherGestureRecognizer === doubleTap))
            || (otherGestureRecognizer === tapPreview && (gestureRecognizer === tap || gestureRecognizer === doubleTap))
            || (gestureRecognizer === pinch && otherGestureRecognizer === pan)
            || (gestureRecognizer === pan && otherGestureRecognizer === pinch)
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            takeOver()
            dragTouches = gesture.numberOfTouches
            invalidate()
        case .changed:
            defer {
                gesture.setTranslation(.zero, in: self)
                dragTouches = gesture.numberOfTouches
            }
            // When a finger lands or lifts, the center of the touches jumps. That isn't a drag.
            guard !pinching, dragTouches == gesture.numberOfTouches else { return }
            let point = gesture.location(in: self)
            let delta = gesture.translation(in: self)
            let start = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
            camera = zoom(camera, by: 1, from: start, to: point)
            invalidate()
        case .ended:
            let speed = gesture.velocity(in: self)
            // Lifting the fingers after a pinch must not throw the map.
            if !reduceMotion, !interacting, CACurrentMediaTime() - lastPinch > 0.25, hypot(speed.x, speed.y) > 100 {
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
            takeOver()
            previousPinchPoint = point
            gesture.scale = 1
        case .changed:
            if pinching, pinchTouches == gesture.numberOfTouches {
                camera = zoom(camera, by: gesture.scale, from: previousPinchPoint, to: point)
            }
            previousPinchPoint = point
            gesture.scale = 1
        default: break
        }
        if pinching { lastPinch = CACurrentMediaTime() }
        pinchTouches = gesture.numberOfTouches
        invalidate()
    }

    @objc private func scrollZoom(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began || gesture.state == .changed {
            takeOver()
            let stored = gesture.location(in: self)
            let point = bounds.contains(stored) && stored != .zero ? stored : page.origin
            let delta = gesture.translation(in: self).y
            camera = zoom(camera, by: exp(-delta / 180), from: point, to: point)
            gesture.setTranslation(.zero, in: self)
        }
        invalidate()
    }

    @objc private func previewTap(_ gesture: UITapGestureRecognizer) {
        guard doubleTap.state != .recognized else { return }
        previewedGroup = tappedGroup(at: gesture.location(in: self))
        placeRing(at: CACurrentMediaTime())
    }

    @objc private func tapMap(_ gesture: UITapGestureRecognizer) {
        let group = previewedGroup ?? tappedGroup(at: gesture.location(in: self))
        previewedGroup = nil
        if let group { open(group) } else { onTapEmpty?() }
        placeRing(at: CACurrentMediaTime())
    }

    private func tappedGroup(at point: CGPoint) -> TappedGroup? {
        guard let hit = Atlas.hit(at: point, lights: hitLights, photos: photoHits) else { return nil }
        return tappedGroup(hit.light, isPhoto: hit.isPhoto)
    }

    @objc private func doubleTapZoom(_ gesture: UITapGestureRecognizer) {
        takeOver()
        invalidate()
        stepZoom(by: 2.6, at: gesture.location(in: self))
    }

    private func tappedGroup(_ light: Atlas.Light, isPhoto: Bool) -> TappedGroup? {
        guard let library, let revision else { return nil }
        let marker = Marker(assetID: library.representative(in: light.id).id, isPhoto: isPhoto)
        let spacing = isPhoto ? Atlas.photoSpacing : Atlas.lightSpacing
        let level = Atlas.level(at: camera.scale, spacing: spacing / page.magnification(at: camera.scale))
        let size = isPhoto ? markers[light.id]?.bounds.width ?? 36 : max(24, min(60, light.diameter(at: camera.scale)))
        let frame = CGRect(x: light.position.x - size / 2, y: light.position.y - size / 2, width: size, height: size)
        return TappedGroup(
            id: light.id, marker: marker, library: library, revision: revision, level: level, frame: frame)
    }

    private func open(_ group: TappedGroup) {
        flight = nil
        invalidate()
        onTapGroup?(group)
    }

    private func rebuildAccessibility() {
        guard voiceOver else {
            accessibilityElements = nil
            return
        }
        if worldAccessibility == nil { worldAccessibility = WorldAccessibility(scene: self) }
        guard let world = worldAccessibility else { return }
        if let library {
            world.accessibilityLabel =
                "Earth, \(Atlas.photoCount(library.count)) in \(Atlas.countryCount(library.coverage.countries.count))"
        } else {
            world.accessibilityLabel = "Earth"
        }
        world.accessibilityFrameInContainerSpace = bounds.insetBy(dx: 10, dy: min(bounds.height / 4, 115))
        let photoTargets = photoHits
        var targets = photoTargets.map { ($0.light, true) }
        targets += hitLights.filter { light in
            exposedMap.contains(light.position)
                && !photoTargets.contains { photo in
                    photo.light.id == light.id
                        || hypot(photo.light.position.x - light.position.x, photo.light.position.y - light.position.y)
                            <= photo.radius
                }
        }.map { ($0, false) }
        targets.sort { $0.0.count != $1.0.count ? $0.0.count > $1.0.count : $0.0.id < $1.0.id }
        var groups: [String: GroupAccessibility] = [:]
        var elements: [Any] = [world]
        if let library {
            for (light, isPhoto) in targets.prefix(22) {
                let id = "\(isPhoto)-\(light.id)"
                let element = groupAccessibility[id] ?? GroupAccessibility(accessibilityContainer: self)
                element.activate = { [weak self] in
                    guard let self, let group = self.tappedGroup(light, isPhoto: isPhoto) else { return }
                    self.open(group)
                }
                element.accessibilityLabel =
                    "\(Atlas.groupName(library.groups[light.id].places)), \(Atlas.photoCount(light.count))"
                element.accessibilityIdentifier = id
                element.accessibilityTraits = .button
                let diameter = max(44, isPhoto ? (markers[light.id]?.bounds.width ?? 0) : 0)
                element.accessibilityFrameInContainerSpace = CGRect(
                    x: light.position.x - diameter / 2,
                    y: light.position.y - diameter / 2,
                    width: diameter, height: diameter)
                groups[id] = element
                elements.append(element)
            }
        }
        groupAccessibility = groups
        if let appleMap { elements.append(appleMap) }
        accessibilityElements = elements
    }

    private final class GroupAccessibility: UIAccessibilityElement {
        var activate: (() -> Void)?

        override func accessibilityActivate() -> Bool {
            guard let activate else { return false }
            activate()
            return true
        }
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

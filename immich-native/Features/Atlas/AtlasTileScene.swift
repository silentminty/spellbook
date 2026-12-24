import UIKit

/// A cropped whole-earth scene with a display link only for its opening turn.
final class AtlasTileScene: UIView {
    private struct Turn {
        let from: AtlasCamera
        let to: AtlasCamera
        let start: CFTimeInterval
    }

    private let size: SpellTileSize
    private let pipeline: ImagePipeline
    private let space = AtlasSpace()
    private let backdrop = AtlasBackdrop()
    private let field = AtlasLightField.Sprites()
    private let marker = AtlasPhotoMarker()

    private var library: Atlas.Library?
    private var revision: Int?
    private var place: Atlas.TilePlace?
    private var restingPoint = GeoPoint(lat: 0, lon: 0)
    private var home: GeoPoint?
    private var drawnCamera = AtlasCamera()
    private var turnRevision: Int
    private var active = false
    private var reduceMotion = false
    private var needsFrame = true
    private var pendingTurn = false
    private var turn: Turn?
    private var displayLink: CADisplayLink?
    private var landTask: Task<Void, Never>?
    private var reveal: UIViewPropertyAnimator?
    private var canDraw: Bool { active && window != nil && !bounds.isEmpty }

    init(size: SpellTileSize, pipeline: ImagePipeline, turnRevision: Int) {
        self.size = size
        self.pipeline = pipeline
        self.turnRevision = turnRevision
        super.init(frame: .zero)
        backgroundColor = AtlasBackdrop.sky
        clipsToBounds = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backdrop.isOpaque = false
        addSubview(space)
        addSubview(backdrop)
        addSubview(field)
        addSubview(marker)
        marker.isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func update(library: Atlas.Library?, revision: Int, place: Atlas.TilePlace?, restingPoint: GeoPoint, home: GeoPoint?,
                turnRevision: Int,
                active: Bool, reduceMotion: Bool) {
        let placeChanged = self.place?.photo.id != place?.photo.id || self.place?.point != place?.point
        let shouldTurn = self.turnRevision != turnRevision && active
        let reduceDuringTurn = reduceMotion && !self.reduceMotion && (turn != nil || reveal != nil)
        guard self.revision != revision || placeChanged || self.turnRevision != turnRevision || self.active != active
                || self.reduceMotion != reduceMotion || self.restingPoint != restingPoint || self.home != home else { return }

        self.library = library
        self.revision = revision
        self.place = place
        self.restingPoint = restingPoint
        self.home = home
        self.turnRevision = turnRevision
        self.active = active
        self.reduceMotion = reduceMotion
        needsFrame = true
        if !active || placeChanged || reduceDuringTurn {
            stop()
        }
        pendingTurn = pendingTurn || shouldTurn || (reduceDuringTurn && active)
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() }
        needsFrame = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard canDraw else { return }
        if backdrop.frame != bounds {
            space.frame = bounds
            backdrop.frame = bounds
            field.frame = bounds
            needsFrame = true
        }
        if backdrop.land == nil, landTask == nil {
            landTask = Task { [weak self] in
                let land = await AtlasLand.bundled.value
                guard !Task.isCancelled, let self else { return }
                self.backdrop.land = land
                if self.canDraw { self.backdrop.setNeedsDisplay() }
            }
        }
        guard needsFrame || pendingTurn else { return }
        needsFrame = false
        if pendingTurn, let place {
            pendingTurn = false
            let target = AtlasTileLayout.camera(at: place.point)
            if reduceMotion {
                UIView.transition(with: self, duration: 0.25, options: .transitionCrossDissolve) {
                    self.render(target)
                    self.backdrop.layer.displayIfNeeded()
                }
            } else {
                let start = home.map(AtlasTileLayout.camera) ?? drawnCamera
                startTurn(from: start, to: target)
            }
        } else if turn == nil {
            render(AtlasTileLayout.camera(at: restingPoint))
        }
    }

    func stop() {
        endTurn()
        pendingTurn = false
        landTask?.cancel()
        landTask = nil
        marker.cancel()
        stopReveal()
        layer.removeAllAnimations()
        needsFrame = true
    }

    private func stopReveal() {
        reveal?.stopAnimation(true)
        reveal = nil
        marker.alpha = 1
        marker.transform = .identity
    }

    private func startTurn(from: AtlasCamera, to: AtlasCamera) {
        if let place {
            let layout = AtlasTileLayout(size: size, bounds: bounds)
            marker.updatePicture(place.photo, diameter: layout.photoDiameter, pipeline: pipeline)
        }
        render(from, turnProgress: 0)
        turn = Turn(from: from, to: to, start: CACurrentMediaTime())
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func endTurn() {
        displayLink?.invalidate()
        displayLink = nil
        turn = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard canDraw, let turn else { stop(); return }
        let progress = (link.targetTimestamp - turn.start) / AtlasTileLayout.turnDuration
        if progress < 1 {
            render(AtlasPage.fly(from: turn.from, to: turn.to, progress: progress), turnProgress: progress)
        } else {
            endTurn()
            render(turn.to)
            openPhoto()
        }
    }

    private func openPhoto() {
        guard !marker.isHidden else { return }
        stopReveal()
        marker.alpha = 0
        marker.transform = CGAffineTransform(scaleX: 0.14, y: 0.14)
        let animator = UIViewPropertyAnimator(duration: AtlasTileLayout.photoDuration, curve: .easeInOut) { [weak self] in
            self?.marker.alpha = 1
            self?.marker.transform = .identity
        }
        animator.addCompletion { [weak self] _ in self?.reveal = nil }
        reveal = animator
        animator.startAnimation()
    }

    private func render(_ camera: AtlasCamera, turnProgress: Double? = nil) {
        drawnCamera = camera
        let moving = turnProgress != nil
        let layout = AtlasTileLayout(size: size, bounds: bounds)
        let page = AtlasPage(bounds: bounds, isPad: false, tile: layout)
        space.display(page: page, camera: camera)
        let pixels = moving ? min(1.5, traitCollection.displayScale) : traitCollection.displayScale
        if backdrop.contentScaleFactor != pixels { backdrop.contentScaleFactor = pixels }
        if backdrop.page.bounds != bounds || backdrop.camera != camera || backdrop.moving != moving {
            backdrop.page = page
            backdrop.camera = camera
            backdrop.moving = moving
            backdrop.setNeedsDisplay()
        }

        guard let library else {
            field.render([])
            marker.isHidden = true
            return
        }
        let scale = camera.scale
        let spacing = Atlas.lightSpacing / page.magnification(at: scale)
        let viewport = page.viewport(at: scale, margin: layout.lightDiameter(count: library.count) / 2)
        let lights = library.visible(camera: camera, in: viewport, spacing: spacing)
        let selected = place.flatMap { library.group(containing: $0.photo.id, at: scale, spacing: spacing) }
        var dots = lights.compactMap { light -> AtlasLightField.Dot? in
            guard light.id != selected else { return nil }
            return .init(point: page.point(light.position, at: scale),
                         diameter: layout.lightDiameter(count: light.count), opacity: light.opacity)
        }
        marker.isHidden = true
        if let place, let selected {
            let projected = camera.projection.project(place.point)
            let point = page.point(projected.offset, at: scale)
            let center = layout.photoCenter(point, progress: AtlasPage.smooth(turnProgress ?? 1))
            if projected.isVisible {
                dots.append(.init(point: center, diameter: layout.lightDiameter(count: library.groups[selected].count),
                                  opacity: projected.opacity))
            }
            if !moving {
                let diameter = layout.photoDiameter
                marker.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
                marker.center = center
                marker.updatePicture(place.photo, diameter: diameter, pipeline: pipeline)
                marker.isHidden = false
            }
        }
        field.render(dots)
    }
}

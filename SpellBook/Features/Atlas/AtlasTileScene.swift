import UIKit

/// A cropped whole-earth scene with a display link only for its opening turn.
final class AtlasTileScene: UIView {
    private struct Turn {
        let from: AtlasCamera
        let to: AtlasCamera
        var start: CFTimeInterval
    }

    private(set) var size: SpellTileSize
    private let space = AtlasSpace()
    private let backdrop = AtlasBackdrop()
    private let field = AtlasLightField.Sprites()

    private(set) var library: Atlas.Library?
    private var revision: Int?
    private var place: Atlas.TilePlace?
    private var restingPoint = GeoPoint(lat: 0, lon: 0)
    private var home: GeoPoint?
    private var drawnCamera = AtlasCamera()
    /// Where the earth on the tile is turned right now, for its flight to the page and back.
    var shownCamera: AtlasCamera { drawnCamera }
    var land: AtlasLand? { backdrop.land }
    private var turnRevision: Int
    private var active = false
    /// Since when a turn stands still. Nil while it may move.
    private var restingSince: CFTimeInterval?
    private var stillOnScreen = false
    private var reduceMotion = false
    private var needsFrame = true
    private var pendingTurn = false
    private var turn: Turn?
    private var displayLink: CADisplayLink?
    private var landTask: Task<Void, Never>?
    private var canDraw: Bool { (active || stillOnScreen) && window != nil && !bounds.isEmpty }

    init(size: SpellTileSize, turnRevision: Int) {
        self.size = size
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
    }

    required init?(coder: NSCoder) { nil }

    func update(
        size: SpellTileSize, library: Atlas.Library?, revision: Int, place: Atlas.TilePlace?, restingPoint: GeoPoint,
        home: GeoPoint?, turnRevision: Int, active: Bool, rests: Bool, stillOnScreen: Bool, reduceMotion: Bool
    ) {
        rest(rests)
        let placeChanged = self.place?.photo.id != place?.photo.id || self.place?.point != place?.point
        let shouldTurn = self.turnRevision != turnRevision && active
        let reduceDuringTurn = reduceMotion && !self.reduceMotion && turn != nil
        guard
            self.revision != revision || placeChanged || self.turnRevision != turnRevision || self.active != active
                || self.reduceMotion != reduceMotion || self.restingPoint != restingPoint || self.home != home
                || self.size != size || self.stillOnScreen != stillOnScreen
        else { return }

        self.library = library
        self.revision = revision
        self.place = place
        self.restingPoint = restingPoint
        self.home = home
        self.turnRevision = turnRevision
        self.active = active
        self.size = size
        self.stillOnScreen = stillOnScreen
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
        layer.removeAllAnimations()
        needsFrame = true
    }

    private func startTurn(from: AtlasCamera, to: AtlasCamera) {
        render(from, moving: true)
        turn = Turn(from: from, to: to, start: CACurrentMediaTime())
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        if restingSince != nil {
            restingSince = CACurrentMediaTime()
            link.isPaused = true
        }
    }

    /// Holds a turn where it is, and lets it go on from there.
    private func rest(_ rests: Bool) {
        guard rests != (restingSince != nil) else { return }
        let now = CACurrentMediaTime()
        if let restingSince { turn?.start += now - restingSince }
        restingSince = rests ? now : nil
        displayLink?.isPaused = rests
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
            render(AtlasPage.fly(from: turn.from, to: turn.to, progress: progress), moving: true)
        } else {
            endTurn()
            render(turn.to)
        }
    }

    private func render(_ camera: AtlasCamera, moving: Bool = false) {
        drawnCamera = camera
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
            return
        }
        let scale = camera.scale
        let spacing = Atlas.lightSpacing / page.magnification(at: scale)
        let viewport = page.viewport(at: scale, margin: layout.lightDiameter(count: library.count) / 2)
        let lights = library.visible(camera: camera, in: viewport, spacing: spacing)
        field.render(
            lights.map { light in
                .init(
                    point: page.point(light.position, at: scale),
                    diameter: layout.lightDiameter(count: light.count), opacity: light.opacity)
            })
    }
}

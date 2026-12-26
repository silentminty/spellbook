import UIKit

/// The earth on its way between the Home tile and the Atlas page: one drawing, whose place, size and crop change.
final class AtlasFlightScene: UIView, TileScene {
    private let size: SpellTileSize
    private let corner: CGFloat
    private let library: Atlas.Library?
    private let pageCamera: AtlasCamera
    /// The tile may still be turning on the way back.
    private let tileCamera: () -> AtlasCamera
    private let clip = UIView()
    private let space = AtlasSpace()
    private let backdrop = AtlasBackdrop()
    private let field = AtlasLightField.Sprites()
    private let words: UIImageView?
    /// The page as it was left. It fades at once.
    private var old: UIView?

    /// To the page as it opens. Nil while the tile has no earth yet.
    convenience init?(from tile: SpellTile, opening place: GeoPoint) {
        guard let drawing = tile.drawing as? AtlasTileScene else { return nil }
        let start = drawing.shownCamera
        self.init(tile: tile, camera: { start }, pageCamera: AtlasTileLayout.camera(at: place))
    }

    /// Back from the page, which looks at `center`. The page's picture hides that its earth was drawn closer.
    convenience init?(backTo tile: SpellTile, center: GeoPoint, page: UIView?) {
        guard let drawing = tile.drawing as? AtlasTileScene else { return nil }
        self.init(
            tile: tile, camera: { [weak drawing] in drawing?.shownCamera ?? AtlasCamera(center: center) },
            pageCamera: AtlasCamera(center: center))
        if let page {
            old = page
            if let words { clip.insertSubview(page, belowSubview: words) } else { clip.addSubview(page) }
        }
    }

    private init?(tile: SpellTile, camera: @escaping () -> AtlasCamera, pageCamera: AtlasCamera) {
        guard let drawing = tile.drawing as? AtlasTileScene, let land = drawing.land else { return nil }
        size = drawing.size
        corner = drawing.size.radius
        library = drawing.library
        tileCamera = camera
        self.pageCamera = pageCamera
        let box = tile.anchor.view?.bounds.size ?? .zero
        words = tile.cover.map { drawn($0, size: box) }
        super.init(frame: .zero)
        clip.clipsToBounds = true
        clip.layer.cornerCurve = .continuous
        clip.backgroundColor = AtlasBackdrop.sky
        backdrop.isOpaque = false
        backdrop.land = land
        backdrop.contentScaleFactor = min(1.5, max(1, UITraitCollection.current.displayScale))
        addSubview(clip)
        for view in [space, backdrop, field] { clip.addSubview(view) }
        if let words { clip.addSubview(words) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    func draw(_ spread: Double, tile: CGRect, page: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let opening = TileFlightPlace.mix(tile, bounds, spread)
        clip.frame = opening
        clip.layer.cornerRadius = corner * (1 - spread)
        let whole = bounds.offsetBy(dx: -opening.minX, dy: -opening.minY)
        for view in [space, backdrop, field] { view.frame = whole }

        let layout = AtlasTileLayout(size: size, bounds: tile)
            .moved(spread, to: AtlasPage(bounds: bounds, isPad: false))
        let earth = AtlasPage(bounds: bounds, isPad: false, tile: layout)
        let camera = AtlasPage.between(tileCamera(), pageCamera, spread)
        space.display(page: earth, camera: camera)
        backdrop.page = earth
        backdrop.camera = camera
        backdrop.moving = true
        backdrop.setNeedsDisplay()
        if let library {
            let lights = library.visible(
                camera: camera,
                in: earth.viewport(at: camera.scale, margin: layout.lightDiameter(count: library.count)),
                spacing: Atlas.lightSpacing / earth.magnification(at: camera.scale))
            field.render(
                lights.map {
                    .init(
                        point: earth.point($0.position, at: camera.scale),
                        diameter: layout.lightDiameter(count: $0.count), opacity: $0.opacity)
                })
        }

        if let words, let size = words.image?.size {
            words.frame = CGRect(x: 0, y: opening.height - size.height, width: size.width, height: size.height)
            words.alpha = 1 - TileFlightPlace.part(spread, from: 0, to: 0.35)
        }
        old?.frame = whole
        old?.alpha = TileFlightPlace.part(spread, from: 0.75, to: 1)
    }
}

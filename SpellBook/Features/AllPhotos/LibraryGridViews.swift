import SwiftUI
import UIKit

// The All photos grid: one `UICollectionView` per zoom level (Days, Months, Months at 5 across, Years) with a "glass depth" pinch.
// This file holds the level geometry, the flow layout and the plain views (tile cell, section header, month pill).
// The controller is in `LibraryGridController.swift`, the SwiftUI host in `LibraryGrid.swift`.

// MARK: - Levels

/// The four levels (Days, Months, Months at 5 across, Years), most zoomed in first. A level's index in this list is the index of its collection view.
enum LibraryLevels {
    static let order: [ZoomLevel] = [.days, .months, .months5, .years]
    /// Month-and-year header height for a column count; the label's font follows the height.
    static func headerHeight(columns: Int) -> CGFloat {
        switch columns {
        case ..<4: 52
        case ..<5: 46
        case ..<8: 40
        case ..<11: 30
        default: 22
        }
    }
}

// MARK: - Layout

/// A flow layout with fixed square items (no per-item size callbacks, so 100k items lay out fast).
final class LibraryFlowLayout: UICollectionViewFlowLayout {
    /// The tile side of a level: whole device pixels, so tiles never straddle one.
    static func tileSide(level: ZoomLevel, regular: Bool, width: CGFloat, scale: CGFloat) -> CGFloat {
        let columns = level.columns(regular: regular)
        return (((width - level.spacing * CGFloat(columns - 1)) / CGFloat(columns)) * scale).rounded(.down) / scale
    }

    init(level: ZoomLevel, regular: Bool, width: CGFloat, scale: CGFloat) {
        super.init()
        let columns = level.columns(regular: regular)
        let gap = level.spacing
        let side = Self.tileSide(level: level, regular: regular, width: width, scale: scale)
        scrollDirection = .vertical
        itemSize = CGSize(width: side, height: side)
        minimumInteritemSpacing = gap
        minimumLineSpacing = gap
        // Years uses the month words' header (the controller makes the first one taller, like the newest month's).
        let header =
            level == .years ? MosaicGeometry.headerHeight(first: false) : LibraryLevels.headerHeight(columns: columns)
        headerReferenceSize = CGSize(width: width, height: header)
        sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
        sectionHeadersPinToVisibleBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

// MARK: - Views

/// One photo: a thumbhash or neutral placeholder, then the thumbnail.
final class LibraryCell: UICollectionViewCell {
    static let reuseID = "LibraryCell"
    private let imageView = UIImageView()
    private var task: Task<Void, Never>?
    private(set) var assetID: String?
    private var maxPixel: Int?
    private var radius: CGFloat = -1
    private let decor = LibraryTileDecor()
    private var landingOutline: UIView?
    var tileRadius: CGFloat { max(0, radius) }
    /// Empty while this tile's photo is still flying in from the page that opened All photos (`PhotoFlight`).
    var waitsForPhoto = false {
        didSet { contentView.alpha = waitsForPhoto ? 0 : 1 }
    }
    /// Starts select mode with this photo (VoiceOver's "Select" action). One shared closure, set by the data source.
    var onSelect: ((String) -> Void)?
    private var isSelecting = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)
        decor.frame = contentView.bounds
        decor.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(decor)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Select mode is reachable without a long press: VoiceOver offers "Select" until select mode is on (then a tap toggles).
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard !isSelecting, let id = assetID, let onSelect else { return nil }
            return [
                UIAccessibilityCustomAction(name: "Select") { _ in
                    onSelect(id); return true
                }
            ]
        }
        set {}
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        assetID = nil
        isSelecting = false
        imageView.image = nil
        imageView.backgroundColor = nil
        accessibilityLabel = nil
        accessibilityTraits = .button
        waitsForPhoto = false
        clearLandingOutline()
        decor.clear()
    }

    /// Shows a placeholder for a photo that isn't loaded yet.
    func showPlaceholder(radius: CGFloat) {
        task?.cancel()
        task = nil
        assetID = nil
        imageView.image = nil
        imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        setRadius(radius)
        clearLandingOutline()
        decor.clear()
        isAccessibilityElement = false
    }

    /// Points out the photo All photos was opened for: it grows, holds for a moment and settles back.
    /// With Reduce Motion only the outline shows. `width` is the grid's, so a tile at the edge grows inward.
    func highlightLanding(in width: CGFloat) {
        clearLandingOutline()
        if !UIAccessibility.isReduceMotionEnabled { popLanding(in: width) }
        let outline = UIView(frame: contentView.bounds.insetBy(dx: 2, dy: 2))
        outline.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        outline.isUserInteractionEnabled = false
        outline.layer.cornerCurve = .continuous
        outline.layer.cornerRadius = max(0, radius - 2)
        outline.layer.borderWidth = 3
        outline.layer.borderColor = UIColor.white.cgColor
        contentView.addSubview(outline)
        landingOutline = outline
        UIView.animate(withDuration: 0.25, delay: 0.55, options: [.allowUserInteraction]) {
            outline.alpha = 0
        } completion: { [weak self] _ in
            if self?.landingOutline === outline { self?.clearLandingOutline() }
        }
    }

    /// A layer animation leaves the real transform alone, so a layout pass meanwhile can't distort the tile.
    private func popLanding(in width: CGFloat) {
        let scale: CGFloat = 1.28, growth = bounds.width * (scale - 1) / 2
        let shift = max(0, growth - frame.minX) - max(0, frame.maxX + growth - width)
        let large = CATransform3DScale(CATransform3DMakeTranslation(shift, 0, 0), scale, scale, 1)
        let small = CATransform3DMakeScale(0.97, 0.97, 1)
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [CATransform3DIdentity, large, large, small, CATransform3DIdentity]
        pop.keyTimes = [0, 0.24, 0.5, 0.84, 1]
        pop.timingFunctions = [
            .init(name: .easeOut), .init(name: .linear), .init(name: .easeInEaseOut), .init(name: .easeOut),
        ]
        pop.duration = 0.75
        layer.zPosition = 1
        contentView.layer.shadowPath = UIBezierPath(roundedRect: contentView.bounds, cornerRadius: radius).cgPath
        contentView.layer.shadowRadius = 14
        contentView.layer.shadowOffset = CGSize(width: 0, height: 6)
        contentView.layer.shadowOpacity = 0.55
        contentView.layer.add(pop, forKey: "landing")
    }

    private func clearLandingOutline() {
        landingOutline?.removeFromSuperview()
        landingOutline = nil
        layer.zPosition = 0
        contentView.layer.shadowOpacity = 0
        contentView.layer.removeAnimation(forKey: "landing")
    }

    private func setRadius(_ r: CGFloat) {
        guard abs(r - radius) > 0.01 else { return }
        radius = r
        imageView.layer.cornerRadius = r
    }

    /// Only the selection mark changed (`selected` is nil outside select mode).
    func setSelected(_ selected: Bool?, animated: Bool) {
        isSelecting = selected != nil
        decor.setSelected(selected, animated: animated)
        accessibilityTraits = selected == true ? [.button, .selected] : .button
    }

    /// Safe to call again with the same values: the photo is only reloaded when the asset or decode size changed.
    func configure(_ asset: Asset, pipeline: ImagePipeline, maxPixel: Int?, style: LibraryTileStyle, selected: Bool?) {
        isAccessibilityElement = true
        accessibilityLabel = asset.accessibilityLabel
        setRadius(style.radius)
        decor.update(asset: asset, style: style, selected: selected, animated: false)
        isSelecting = selected != nil
        accessibilityTraits = selected == true ? [.button, .selected] : .button
        let sameAsset = assetID == asset.id
        guard !sameAsset || self.maxPixel != maxPixel else { return }
        if !sameAsset {
            waitsForPhoto = false
            clearLandingOutline()
        }
        assetID = asset.id
        self.maxPixel = maxPixel
        task?.cancel()
        task = nil
        let id = asset.id
        if let hit = pipeline.cached(id, .thumbnail, maxPixel: maxPixel)
            ?? (maxPixel != nil ? pipeline.cached(id, .thumbnail) : nil)
        {
            imageView.backgroundColor = nil
            imageView.image = hit
            return
        }
        // Keep what's shown when only the decode size changed; otherwise start from the thumbhash.
        if !sameAsset || imageView.image == nil {
            imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
            imageView.image = asset.thumbhash.flatMap { LibraryThumbhashCache.image($0) }
        }
        task = Task { [weak self] in
            for delay in [0, 500, 2000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                if Task.isCancelled { return }
                guard let img = try? await pipeline.image(id, .thumbnail, maxPixel: maxPixel), !Task.isCancelled else {
                    continue
                }
                guard let self, self.assetID == id else { return }
                self.imageView.backgroundColor = nil
                UIView.transition(
                    with: self.imageView, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]
                ) {
                    self.imageView.image = img
                }
                return
            }
        }
    }
}

/// How a Years tile is drawn: its size in device pixels and the corner radius baked into its image.
struct LibraryYearTile: Equatable {
    var pixelSide: Int
    var scale: CGFloat
    var radius: CGFloat
}

/// Years photos with their rounded corners already drawn in. Years shows 400+ tiles per screen, and giving that many
/// layers a corner mask (`cornerRadius` + `masksToBounds`) makes every frame of a scrub jump or a fling cost the render
/// server a mask pass per tile. A bitmap with transparent corners costs nothing extra: it is drawn once, off the main
/// thread, when the photo arrives.
@MainActor enum LibraryYearImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    private static func key(_ id: String, maxPixel: Int?, tile: LibraryYearTile) -> NSString {
        "\(id)|\(maxPixel ?? 0)|\(tile.pixelSide)|\(Int(tile.radius * 10))" as NSString
    }

    static func cached(_ id: String, maxPixel: Int?, tile: LibraryYearTile) -> UIImage? {
        cache.object(forKey: key(id, maxPixel: maxPixel, tile: tile))
    }

    /// The photo cropped to the tile's square, corners rounded (fetching the thumbnail first if needed).
    static func load(_ id: String, pipeline: ImagePipeline, maxPixel: Int?, tile: LibraryYearTile) async throws
        -> UIImage
    {
        let raw = try await pipeline.image(id, .thumbnail, maxPixel: maxPixel)
        let out = await Task.detached(priority: .userInitiated) { render(raw, tile: tile) }.value
        cache.setObject(out, forKey: key(id, maxPixel: maxPixel, tile: tile), cost: tile.pixelSide * tile.pixelSide * 4)
        return out
    }

    nonisolated static func render(_ raw: UIImage, tile: LibraryYearTile) -> UIImage {
        let side = CGFloat(tile.pixelSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIBezierPath(
                roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: tile.radius * tile.scale
            ).addClip()
            let w = raw.size.width, h = raw.size.height
            guard w > 0, h > 0 else { return }
            let k = max(side / w, side / h)
            raw.draw(in: CGRect(x: (side - w * k) / 2, y: (side - h * k) / 2, width: w * k, height: h * k))
        }
        guard let cg = image.cgImage else { return image }
        return UIImage(cgImage: cg, scale: tile.scale, orientation: .up)
    }
}

/// A Years tile. A scrub jump replaces every tile on screen (400+), so this cell is as light as a cell gets: the photo
/// is the contents of the content view's layer (no image view, no badges, no selection overlay, no corner mask: see
/// `LibraryYearImages`, no animations), and Years has no selection.
final class LibraryYearCell: UICollectionViewCell {
    static let reuseID = "LibraryYearCell"
    private var task: Task<Void, Never>?
    private var asset: Asset?
    private(set) var assetID: String?
    private var maxPixel: Int?
    private var tile = LibraryYearTile(pixelSide: 0, scale: 1, radius: 0)
    /// The rounded photo is showing (otherwise a placeholder, the thumbhash, or the square thumbnail until it is rounded).
    private var hasPhoto = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.contentsGravity = .resizeAspectFill
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Built only when VoiceOver asks, not for every tile of every jump.
    override var accessibilityLabel: String? {
        get { asset?.accessibilityLabel }
        set {}
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        asset = nil
        assetID = nil
        hasPhoto = false
        contentView.layer.contents = nil
    }

    private static let placeholder = UIColor.white.withAlphaComponent(0.05).cgColor

    /// Shows an empty tile for a photo that isn't loaded yet.
    func showPlaceholder() {
        task?.cancel()
        task = nil
        asset = nil
        assetID = nil
        hasPhoto = false
        contentView.layer.contents = nil
        contentView.layer.backgroundColor = Self.placeholder
        isAccessibilityElement = false
    }

    private func show(_ image: UIImage) {
        let layer = contentView.layer
        layer.contentsScale = image.scale
        layer.contents = image.cgImage
        layer.backgroundColor = nil
    }

    /// Safe to call again with the same values. `loadsImages` is false while the scrubber is dragged: the photo then
    /// shows only if it is already in memory (or as its thumbhash), and `load(pipeline:)` fetches it once the jumping stops.
    func configure(_ asset: Asset, pipeline: ImagePipeline, maxPixel: Int?, tile: LibraryYearTile, loadsImages: Bool) {
        isAccessibilityElement = true
        self.asset = asset
        if assetID != asset.id || self.maxPixel != maxPixel || self.tile != tile {
            assetID = asset.id
            self.maxPixel = maxPixel
            self.tile = tile
            // Rounds only the background color (no `masksToBounds`, so no mask pass); the photos come pre-rounded.
            contentView.layer.cornerRadius = tile.radius
            task?.cancel()
            task = nil
            if let hit = LibraryYearImages.cached(asset.id, maxPixel: maxPixel, tile: tile) {
                show(hit)
                hasPhoto = true
            } else {
                hasPhoto = false
                if let raw = pipeline.cached(asset.id, .thumbnail, maxPixel: maxPixel) {
                    show(raw)
                } else if loadsImages {
                    contentView.layer.backgroundColor = Self.placeholder
                    contentView.layer.contents = asset.thumbhash.flatMap { LibraryThumbhashCache.image($0)?.cgImage }
                } else {
                    // Scrubbing: the photo's average color, so a jump lands on a mosaic of the year's colors.
                    contentView.layer.backgroundColor =
                        asset.thumbhash.flatMap { LibraryThumbhashCache.averageColor($0) } ?? Self.placeholder
                    contentView.layer.contents = nil
                }
            }
        }
        if loadsImages { load(pipeline: pipeline) }
    }

    /// Fetches and rounds the photo if it isn't shown that way yet (and no fetch is running).
    func load(pipeline: ImagePipeline) {
        guard !hasPhoto, task == nil, let id = assetID else { return }
        let maxPixel = maxPixel
        let tile = tile
        if contentView.layer.contents == nil, let hash = asset?.thumbhash,
            let placeholder = LibraryThumbhashCache.image(hash)?.cgImage
        {
            contentView.layer.contents = placeholder
        }
        task = Task { [weak self] in
            for delay in [0, 500, 2000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                if Task.isCancelled { return }
                guard
                    let img = try? await LibraryYearImages.load(id, pipeline: pipeline, maxPixel: maxPixel, tile: tile),
                    !Task.isCancelled
                else { continue }
                guard let self, self.assetID == id else { return }
                self.show(img)
                self.hasPhoto = true
                self.task = nil
                return
            }
            guard let self, self.assetID == id else { return }
            self.task = nil
        }
    }
}

/// Decoded thumbhash placeholders, so reused cells don't decode the same hash twice.
@MainActor enum LibraryThumbhashCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 4000
        return c
    }()

    static func image(_ hash: String) -> UIImage? {
        if let hit = cache.object(forKey: hash as NSString) { return hit }
        guard let img = Thumbhash.image(base64: hash) else { return nil }
        cache.setObject(img, forKey: hash as NSString)
        return img
    }

    private static let colors: NSCache<NSString, UIColor> = {
        let c = NSCache<NSString, UIColor>()
        c.countLimit = 20000
        return c
    }()

    /// The photo's average color (from the hash header, no image decode): what a Years tile shows while scrubbing.
    static func averageColor(_ hash: String) -> CGColor? {
        if let hit = colors.object(forKey: hash as NSString) { return hit.cgColor }
        guard let c = Thumbhash.averageRGBA(base64: hash) else { return nil }
        let color = UIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
        colors.setObject(color, forKey: hash as NSString)
        return color.cgColor
    }
}

/// A month-and-year header whose font follows its live height, so it eases through the steps.
final class LibraryHeader: UICollectionReusableView {
    static let reuseID = "LibraryHeader"
    private let label = UILabel()
    private let selectAll = LibrarySelectAllButton()
    private var fontSize: CGFloat = -1
    private var labelToEdge: NSLayoutConstraint!
    private var labelToButton: NSLayoutConstraint!
    var onSelectAll: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textColor = .white
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.translatesAutoresizingMaskIntoConstraints = false
        selectAll.translatesAutoresizingMaskIntoConstraints = false
        selectAll.addAction(UIAction { [weak self] _ in self?.onSelectAll?() }, for: .touchUpInside)
        addSubview(label)
        addSubview(selectAll)
        labelToEdge = label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        labelToButton = label.trailingAnchor.constraint(equalTo: selectAll.leadingAnchor, constant: -8)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            labelToEdge,
            selectAll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            selectAll.centerYAnchor.constraint(equalTo: label.centerYAnchor),
        ])
        // The header is a heading; the button is its own accessibility element.
        isAccessibilityElement = false
        label.isAccessibilityElement = true
        label.accessibilityTraits = .header
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Shows or hides the header's Select all pill.
    func setSelectAll(_ state: LibrarySelectAllState) {
        selectAll.set(state)
        if state == .hidden {
            labelToButton.isActive = false
            labelToEdge.isActive = true
        } else {
            labelToEdge.isActive = false
            labelToButton.isActive = true
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onSelectAll = nil
    }

    var title = "" {
        didSet {
            label.text = title
            label.accessibilityLabel = title
        }
    }

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        let size = (layoutAttributes.size.height * 0.5).rounded()
        if abs(size - fontSize) >= 1 {
            fontSize = size
            label.font = .systemFont(ofSize: size, weight: .heavy)
        }
    }
}

// MARK: - Month pill

/// A glass pill that names the month under the fingers while a pinch runs.
final class LibraryMonthPill: UIView {
    private let glass = UIVisualEffectView(effect: UIGlassEffect())
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        // Collection views are brought to the front at hand-overs; this keeps the pill drawn above them.
        layer.zPosition = 1
        glass.cornerConfiguration = .capsule()
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(label)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -18),
            label.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var text: String {
        get { label.text ?? "" }
        set { label.text = newValue }
    }
}

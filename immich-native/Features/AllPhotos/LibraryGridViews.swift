import SwiftUI
import UIKit

// The All photos grid: one `UICollectionView` per zoom level (Days, Months, Years) with a "glass depth" pinch.
// This file holds the level geometry, the flow layout and the plain views (tile cell, section header, month pill).
// The controller is in `LibraryGridController.swift`, the SwiftUI host in `LibraryGrid.swift`.

// MARK: - Levels

/// The three levels, most zoomed in first. A level's index in this list is the index of its collection view.
enum LibraryLevels {
    static let order: [ZoomLevel] = [.days, .months, .years]
    /// The Years level's year header (its label is half this tall).
    static let yearHeaderHeight: CGFloat = 60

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
        let header = level == .years ? LibraryLevels.yearHeaderHeight : LibraryLevels.headerHeight(columns: columns)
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

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        assetID = nil
        imageView.image = nil
        imageView.backgroundColor = nil
        accessibilityLabel = nil
        accessibilityTraits = .button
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
        decor.clear()
        isAccessibilityElement = false
    }

    private func setRadius(_ r: CGFloat) {
        guard abs(r - radius) > 0.01 else { return }
        radius = r
        imageView.layer.cornerRadius = r
    }

    /// Only the selection mark changed (`selected` is nil outside select mode).
    func setSelected(_ selected: Bool?, animated: Bool) {
        decor.setSelected(selected, animated: animated)
        accessibilityTraits = selected == true ? [.button, .selected] : .button
    }

    /// Safe to call again with the same values: the photo is only reloaded when the asset or decode size changed.
    func configure(_ asset: Asset, pipeline: ImagePipeline, maxPixel: Int?, style: LibraryTileStyle, selected: Bool?) {
        isAccessibilityElement = true
        accessibilityLabel = asset.accessibilityLabel
        setRadius(style.radius)
        decor.update(asset: asset, style: style, selected: selected, animated: false)
        accessibilityTraits = selected == true ? [.button, .selected] : .button
        let sameAsset = assetID == asset.id
        guard !sameAsset || self.maxPixel != maxPixel else { return }
        assetID = asset.id
        self.maxPixel = maxPixel
        task?.cancel()
        task = nil
        let id = asset.id
        if let hit = pipeline.cached(id, .thumbnail, maxPixel: maxPixel) ?? (maxPixel != nil ? pipeline.cached(id, .thumbnail) : nil) {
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
                guard let img = try? await pipeline.image(id, .thumbnail, maxPixel: maxPixel), !Task.isCancelled else { continue }
                guard let self, self.assetID == id else { return }
                self.imageView.backgroundColor = nil
                UIView.transition(with: self.imageView, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.imageView.image = img
                }
                return
            }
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


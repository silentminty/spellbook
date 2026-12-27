import SwiftUI
import UIKit

// What the collection-view grid needs to dress a tile like `AssetTile` (badges, selection mark), and the
// small pure rules behind select mode. Views here are cheap to update again with the same values: the grid reuses
// cells and reconfigures visible ones whenever a month loads or the selection changes.

// MARK: - Rules (pure, tested)

/// How a tile is dressed at a level.
nonisolated struct LibraryTileStyle: Equatable {
    var radius: CGFloat
    var showsBadges: Bool

    /// `AssetTile` draws badges only on tiles at least this wide.
    static let minBadgeSide: CGFloat = 56

    @MainActor static func style(for level: ZoomLevel) -> LibraryTileStyle {
        LibraryTileStyle(radius: level.tileRadius, showsBadges: level != .years)
    }

    func badgesVisible(side: CGFloat) -> Bool { showsBadges && side >= Self.minBadgeSide }

    /// The selection mark's point size: `AssetTile` uses 28 % of the tile, at most 22 pt.
    static func markSize(side: CGFloat) -> CGFloat { min(22, side * 0.28) }
}

/// What a header's "Select all" button shows.
nonisolated enum LibrarySelectAllState: Equatable {
    case hidden
    case selectAll
    case deselect

    /// `ids` are the loaded photos of the header's section. Stops at the first photo that isn't selected.
    static func of(ids: some Sequence<String>, selecting: Bool, isSelected: (String) -> Bool) -> LibrarySelectAllState {
        guard selecting else { return .hidden }
        var any = false
        for id in ids {
            any = true
            if !isSelected(id) { return .selectAll }
        }
        return any ? .deselect : .hidden
    }
}

nonisolated enum LibrarySelectionDiff {
    /// The photos whose selected state changed between two selections.
    static func changed(from old: Set<String>, to new: Set<String>) -> Set<String> {
        old.symmetricDifference(new)
    }
}

nonisolated enum LibraryDragSelect {
    /// Only drags that start horizontally paint; vertical drags scroll (as in the SwiftUI grid).
    static func startsPainting(translation: CGPoint) -> Bool {
        abs(translation.x) > abs(translation.y)
    }
}

// MARK: - Badges

/// A small dark capsule with an SF Symbol and/or text, like `AssetTile`'s badges.
final class LibraryBadge: UIView {
    private let icon = UIImageView()
    private let label = UILabel()
    private var symbol: String?
    private var text: String?
    private(set) var fitted = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.55)
        icon.tintColor = .white
        icon.contentMode = .center
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        label.textColor = .white
        addSubview(icon)
        addSubview(label)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func set(symbol: String?, text: String?) {
        guard symbol != self.symbol || text != self.text else { return }
        self.symbol = symbol
        self.text = text
        icon.image = symbol.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        }
        icon.isHidden = icon.image == nil
        label.text = text
        label.isHidden = text == nil
        let iconSize = icon.image?.size ?? .zero
        let labelSize = text == nil ? .zero : label.sizeThatFits(CGSize(width: 200, height: 40))
        let gap: CGFloat = icon.image != nil && text != nil ? 2 : 0
        let height = max(iconSize.height, ceil(labelSize.height)) + 6
        fitted = CGSize(width: ceil(iconSize.width + gap + labelSize.width) + 10, height: height)
        icon.frame = CGRect(x: 5, y: 3, width: iconSize.width, height: height - 6)
        label.frame = CGRect(x: 5 + iconSize.width + gap, y: 3, width: ceil(labelSize.width), height: height - 6)
    }
}

// MARK: - Selection overlay

/// The dim, white outline and check circle of a selected tile (or the empty circle of an unselected one in select mode).
final class LibrarySelectionOverlay: UIView {
    private let dim = UIView()
    private let mark = UIImageView()
    private var state: Bool?
    private var radius: CGFloat = 0
    private var markSide: CGFloat = 0
    private static var symbols: [String: UIImage] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        dim.layer.borderColor = UIColor.white.cgColor
        dim.layer.borderWidth = 2
        dim.layer.cornerCurve = .continuous
        dim.alpha = 0
        mark.contentMode = .center
        mark.layer.shadowColor = UIColor.black.cgColor
        mark.layer.shadowOpacity = 0.5
        mark.layer.shadowRadius = 3
        mark.layer.shadowOffset = .zero
        addSubview(dim)
        addSubview(mark)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `nil`: not in select mode, nothing shows. `animated` fades the dim and swaps the mark (a tile the user just toggled).
    func set(_ selected: Bool?, radius: CGFloat, animated: Bool) {
        let changed = selected != state
        state = selected
        if abs(radius - self.radius) > 0.01 {
            self.radius = radius
            dim.layer.cornerRadius = radius
        }
        guard let on = selected else {
            isHidden = true
            return
        }
        isHidden = false
        updateMark(animated: animated && changed)
        let alpha: CGFloat = on ? 1 : 0
        if animated, changed {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.dim.alpha = alpha
            }
        } else {
            dim.alpha = alpha
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        let side = LibraryTileStyle.markSize(side: bounds.width)
        if abs(side - markSide) > 0.01 {
            markSide = side
            updateMark(animated: false)
        }
        let box = ceil(side * 1.25)
        mark.frame = CGRect(x: bounds.width - 6 - box, y: bounds.height - 6 - box, width: box, height: box)
    }

    private func updateMark(animated: Bool) {
        guard let on = state, markSide > 0 else { return }
        let key = "\(on)-\(Int(markSide * 4))"
        let image: UIImage?
        if let hit = Self.symbols[key] {
            image = hit
        } else {
            let config = UIImage.SymbolConfiguration(pointSize: markSide, weight: .semibold)
                .applying(UIImage.SymbolConfiguration(paletteColors: on ? [.black, .white] : [.white, .clear]))
            image = UIImage(systemName: on ? "checkmark.circle.fill" : "circle", withConfiguration: config)
            if let image { Self.symbols[key] = image }
        }
        if animated {
            UIView.transition(with: mark, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.mark.image = image
            }
        } else {
            mark.image = image
        }
    }
}

// MARK: - Tile decoration

/// Everything drawn over a tile's photo: the badges and the selection overlay.
final class LibraryTileDecor: UIView {
    private var topLeading: LibraryBadge?
    private var topTrailing: LibraryBadge?
    private var bottomLeading: LibraryBadge?
    private var bottomTrailing: LibraryBadge?
    private let selection = LibrarySelectionOverlay()
    private var style = LibraryTileStyle(radius: 4, showsBadges: false)
    private var facets: Facets?

    /// What the badges need from an asset.
    private struct Facets: Equatable {
        var livePhoto: Bool
        var stack: Int
        var favorite: Bool
        var video: Bool
        var durationMs: Int?
        var onlyOnPhone: Bool

        init(_ a: Asset) {
            livePhoto = a.isLivePhoto
            stack = a.stackCount ?? 0
            favorite = a.isFavorite
            video = a.isVideo
            durationMs = a.durationMs
            onlyOnPhone = a.isOnlyOnPhone
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        addSubview(selection)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(asset: Asset?, style: LibraryTileStyle, selected: Bool?, animated: Bool) {
        let newFacets = asset.map(Facets.init)
        if newFacets != facets || style != self.style {
            facets = newFacets
            self.style = style
            setNeedsLayout()
        }
        selection.set(selected, radius: style.radius, animated: animated)
    }

    /// Only the selection mark changed (a tap or drag in select mode).
    func setSelected(_ selected: Bool?, animated: Bool) {
        selection.set(selected, radius: style.radius, animated: animated)
    }

    func clear() {
        facets = nil
        selection.set(nil, radius: style.radius, animated: false)
        for b in [topLeading, topTrailing, bottomLeading, bottomTrailing] { b?.isHidden = true }
    }

    private func badge(_ slot: ReferenceWritableKeyPath<LibraryTileDecor, LibraryBadge?>) -> LibraryBadge {
        if let b = self[keyPath: slot] { return b }
        let b = LibraryBadge()
        insertSubview(b, belowSubview: selection)
        self[keyPath: slot] = b
        return b
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        selection.frame = bounds
        guard let f = facets, style.badgesVisible(side: bounds.width) else {
            for b in [topLeading, topTrailing, bottomLeading, bottomTrailing] { b?.isHidden = true }
            return
        }
        let pad: CGFloat = 5
        place(f.livePhoto ? (symbol: "livephoto", text: nil) : nil, slot: \.topLeading) { b in CGPoint(x: pad, y: pad) }
        place(f.stack > 1 ? (symbol: "square.stack.fill", text: "\(f.stack)") : nil, slot: \.topTrailing) { b in
            CGPoint(x: self.bounds.width - pad - b.fitted.width, y: pad)
        }
        place(f.favorite ? (symbol: "heart.fill", text: nil) : nil, slot: \.bottomLeading) { b in
            CGPoint(x: pad, y: self.bounds.height - pad - b.fitted.height)
        }
        let video: (symbol: String?, text: String?)? =
            f.video ? (f.durationMs.map { (nil, LocalClock.duration(ms: $0)) } ?? ("play.fill", nil)) : nil
        // Shares its corner with a video's length.
        let corner = f.onlyOnPhone ? (symbol: Asset.notUploadedSymbol, text: video?.text) : video
        place(corner, slot: \.bottomTrailing) { b in
            CGPoint(x: self.bounds.width - pad - b.fitted.width, y: self.bounds.height - pad - b.fitted.height)
        }
    }

    private func place(
        _ content: (symbol: String?, text: String?)?, slot: ReferenceWritableKeyPath<LibraryTileDecor, LibraryBadge?>,
        origin: (LibraryBadge) -> CGPoint
    ) {
        guard let content else {
            self[keyPath: slot]?.isHidden = true
            return
        }
        let b = badge(slot)
        b.set(symbol: content.symbol, text: content.text)
        b.isHidden = false
        let o = origin(b)
        b.frame = CGRect(origin: o, size: b.fitted)
        b.layer.cornerRadius = b.fitted.height / 2
    }
}

// MARK: - Select all

/// The small glass "Select all" / "Deselect" pill in a header; its touch area is at least 44 pt tall.
final class LibrarySelectAllButton: UIButton {
    private var current = LibrarySelectAllState.hidden

    override init(frame: CGRect) {
        super.init(frame: frame)
        var config = UIButton.Configuration.glass()
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var out = attrs
            out.font = .systemFont(ofSize: 13, weight: .medium)
            return out
        }
        configuration = config
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func set(_ state: LibrarySelectAllState) {
        guard state != current else { return }
        current = state
        isHidden = state == .hidden
        guard state != .hidden else { return }
        configuration?.title = state == .deselect ? "Deselect" : "Select all"
        accessibilityLabel = state == .deselect ? "Deselect all in section" : "Select all in section"
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -6, dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }
}

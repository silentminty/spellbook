import SwiftUI
import UIKit

// The living mosaic of the Months level in the collection-view grid: a layout that places the huge
// month word, the 3×3 hero block and the plain tile rows of each month arithmetically, and the UIKit views it
// uses (month header, hero). The rules are those of the SwiftUI mosaic it replaced.
//
// Nothing here is O(library) per frame: a month's frames come from a few multiplications, month origins are a
// prefix-sum array built once per snapshot change (O(months)), and `layoutAttributesForElements(in:)`
// binary-searches that array.

// MARK: - Model

/// What the layout needs to know about one month. The hero's first pick leaves the flow, so `items` is the number
/// of ordinary cells: the month's photos minus the hero's first pick when the month has a hero.
struct MosaicMonthShape: Equatable {
    var items: Int
    var hero: Bool
    /// The hero sits on the leading side (`MosaicHero.heroLeading`).
    var leading: Bool
}

/// The months of the current snapshot, shared by the data source and the layout so they always agree.
final class MosaicModel {
    private(set) var months: [MosaicMonthShape] = []
    private(set) var revision = 0

    func set(_ months: [MosaicMonthShape]) {
        guard months != self.months else { return }
        self.months = months
        revision &+= 1
    }
}

// MARK: - Geometry

/// Pure frame arithmetic for one month, relative to the month's top edge. Tested without a collection view.
struct MosaicGeometry {
    let columns: Int
    let tile: CGFloat
    let gap: CGFloat

    /// Font size of the month word: the newest month's is larger.
    static func wordSize(first: Bool) -> CGFloat { first ? 112 : 88 }
    /// 20 pt above the word, 2 pt below it, a 24 pt info line, 8 pt below.
    static func headerHeight(first: Bool) -> CGFloat { wordSize(first: first) + 54 }
    static let bottomInset: CGFloat = 10

    var pitch: CGFloat { tile + gap }
    /// The hero is a square of this many tiles a side.
    static let heroSpan = 3
    var heroSide: CGFloat { CGFloat(Self.heroSpan) * tile + CGFloat(Self.heroSpan - 1) * gap }
    /// Photos in the rows beside the hero for a column count (the hero takes `heroSpan` columns and rows).
    static func heroBesideCount(columns: Int) -> Int { max(0, columns - heroSpan) * heroSpan }
    /// Tile columns beside the hero.
    var besideColumns: Int { max(0, columns - Self.heroSpan) }

    /// Photos in the rows beside the hero (zero without a hero).
    func besideItems(_ m: MosaicMonthShape) -> Int { m.hero ? min(m.items, Self.heroSpan * besideColumns) : 0 }

    /// Height of the photos below the header: the hero block (`heroSpan` tile rows), then the plain rows.
    func bodyHeight(_ m: MosaicMonthShape) -> CGFloat {
        if m.hero {
            let rest = max(0, m.items - Self.heroSpan * besideColumns)
            let rows = (rest + columns - 1) / columns
            return heroSide + CGFloat(rows) * pitch
        }
        let rows = (m.items + columns - 1) / columns
        return rows > 0 ? CGFloat(rows) * pitch - gap : 0
    }

    func sectionHeight(_ m: MosaicMonthShape, first: Bool) -> CGFloat {
        Self.headerHeight(first: first) + bodyHeight(m) + Self.bottomInset
    }

    /// Frame of cell `item` in a month, with y measured from the top of the photos (below the header).
    func itemFrame(_ m: MosaicMonthShape, item: Int) -> CGRect {
        let beside = besideItems(m)
        let row: Int, col: Int
        var x: CGFloat = 0
        if item < beside {
            row = item / besideColumns
            col = item % besideColumns
            if m.leading { x = CGFloat(Self.heroSpan) * pitch }
        } else {
            let j = item - beside
            row = (m.hero ? Self.heroSpan : 0) + j / columns
            col = j % columns
        }
        return CGRect(x: x + CGFloat(col) * pitch, y: CGFloat(row) * pitch, width: tile, height: tile)
    }

    func heroFrame(_ m: MosaicMonthShape) -> CGRect {
        CGRect(x: m.leading ? 0 : CGFloat(besideColumns) * pitch, y: 0, width: heroSide, height: heroSide)
    }

    /// The cells whose frames can touch the vertical band `minY...maxY` (relative to the top of the photos).
    func items(_ m: MosaicMonthShape, minY: CGFloat, maxY: CGFloat) -> [Int] {
        guard m.items > 0, maxY >= 0, pitch > 0 else { return [] }
        var out: [Int] = []
        let beside = besideItems(m)
        if beside > 0, minY <= heroSide { out.append(contentsOf: 0..<beside) }
        let firstRow = m.hero ? Self.heroSpan : 0
        let flowItems = m.items - beside
        guard flowItems > 0 else { return out }
        let rows = (flowItems + columns - 1) / columns
        let lo = max(0, Int((minY / pitch).rounded(.down)) - firstRow)
        let hi = min(rows - 1, Int((maxY / pitch).rounded(.down)) - firstRow)
        guard lo <= hi else { return out }
        let start = beside + lo * columns
        let end = min(m.items, beside + (hi + 1) * columns)
        if start < end { out.append(contentsOf: start..<end) }
        return out
    }
}

// MARK: - Layout

/// The Months level: a header (month word), a hero block and tile rows per month, in one section per month.
/// The hero is a supplementary view of kind `heroKind` at `(section, 0)`; cells are the month's other photos.
final class MosaicLayout: UICollectionViewLayout {
    static let heroKind = "mosaic-hero"
    static let headerKind = UICollectionView.elementKindSectionHeader

    private let model: MosaicModel
    let geometry: MosaicGeometry
    private var origins: [CGFloat] = [0]
    private var builtRevision = -1

    init(model: MosaicModel, geometry: MosaicGeometry) {
        self.model = model
        self.geometry = geometry
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func prepare() {
        super.prepare()
        guard builtRevision != model.revision else { return }
        builtRevision = model.revision
        var y: CGFloat = 0
        var out: [CGFloat] = [0]
        out.reserveCapacity(model.months.count + 1)
        for (s, m) in model.months.enumerated() {
            y += geometry.sectionHeight(m, first: s == 0)
            out.append(y)
        }
        origins = out
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: origins.last ?? 0)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    /// The month whose rows contain `y` (clamped).
    func section(containing y: CGFloat) -> Int {
        let n = model.months.count
        guard n > 0 else { return 0 }
        var lo = 0, hi = n - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if origins[mid] <= y { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// The month whose hero block contains `point`, if any.
    func heroSection(at point: CGPoint) -> Int? {
        guard !model.months.isEmpty else { return nil }
        let s = section(containing: point.y)
        guard model.months[s].hero, let f = heroAttributes(s)?.frame, f.contains(point) else { return nil }
        return s
    }

    private func bodyTop(_ s: Int) -> CGFloat { origins[s] + MosaicGeometry.headerHeight(first: s == 0) }

    private func headerAttributes(_ s: Int) -> UICollectionViewLayoutAttributes? {
        guard model.months.indices.contains(s), origins.indices.contains(s + 1) else { return nil }
        let a = UICollectionViewLayoutAttributes(
            forSupplementaryViewOfKind: Self.headerKind, with: IndexPath(item: 0, section: s))
        a.frame = CGRect(
            x: 0, y: origins[s], width: collectionView?.bounds.width ?? 0,
            height: MosaicGeometry.headerHeight(first: s == 0))
        a.zIndex = 2
        return a
    }

    private func heroAttributes(_ s: Int) -> UICollectionViewLayoutAttributes? {
        guard model.months.indices.contains(s), origins.indices.contains(s + 1), model.months[s].hero else {
            return nil
        }
        let a = UICollectionViewLayoutAttributes(
            forSupplementaryViewOfKind: Self.heroKind, with: IndexPath(item: 0, section: s))
        a.frame = geometry.heroFrame(model.months[s]).offsetBy(dx: 0, dy: bodyTop(s))
        return a
    }

    private func itemAttributes(_ path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard model.months.indices.contains(path.section), origins.indices.contains(path.section + 1) else {
            return nil
        }
        let m = model.months[path.section]
        guard path.item >= 0, path.item < m.items else { return nil }
        let a = UICollectionViewLayoutAttributes(forCellWith: path)
        a.frame = geometry.itemFrame(m, item: path.item).offsetBy(dx: 0, dy: bodyTop(path.section))
        return a
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        itemAttributes(indexPath)
    }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: String, at indexPath: IndexPath)
        -> UICollectionViewLayoutAttributes?
    {
        switch elementKind {
        case Self.headerKind: headerAttributes(indexPath.section)
        case Self.heroKind: heroAttributes(indexPath.section)
        default: nil
        }
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let n = model.months.count
        guard n > 0, origins.count == n + 1 else { return [] }
        var out: [UICollectionViewLayoutAttributes] = []
        var s = section(containing: rect.minY)
        while s < n, origins[s] < rect.maxY {
            let m = model.months[s]
            if let h = headerAttributes(s), h.frame.intersects(rect) { out.append(h) }
            if let hero = heroAttributes(s), hero.frame.intersects(rect) { out.append(hero) }
            let top = bodyTop(s)
            for i in geometry.items(m, minY: rect.minY - top, maxY: rect.maxY - top) {
                if let a = itemAttributes(IndexPath(item: i, section: s)), a.frame.intersects(rect) { out.append(a) }
            }
            s += 1
        }
        return out
    }
}

// MARK: - Month header

/// The huge thin month (or year) word with its info line. The word drifts sideways with the header's distance from the top
/// of the view (`setParallax`, called by the controller for the few visible headers while scrolling).
final class MosaicMonthHeader: UICollectionReusableView {
    static let reuseID = "MosaicMonthHeader"
    private let word = UILabel()
    private let info = UILabel()
    private let hint = UILabel()
    private let selectAll = LibrarySelectAllButton()
    private var size: CGFloat = 88
    private var direction: CGFloat = 1
    private var isFirst = false
    private var hintAllowed = true
    var onTap: (() -> Void)?
    var onSelectAll: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        word.textColor = .white
        word.isUserInteractionEnabled = true
        word.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        hint.font = .systemFont(ofSize: 12, weight: .medium)
        hint.textColor = UIColor.white.withAlphaComponent(0.6)
        hint.textAlignment = .right
        selectAll.addAction(UIAction { [weak self] _ in self?.onSelectAll?() }, for: .touchUpInside)
        for v in [word, info, hint, selectAll] { addSubview(v) }
        isAccessibilityElement = true
        accessibilityTraits = [.header, .button]
        accessibilityHint = "Opens the jump list"
    }

    /// Shows the Select all pill in select mode (in place of the first month's "tap the month to jump" hint).
    func setSelectAll(_ state: LibrarySelectAllState) {
        selectAll.set(state)
        hint.isHidden = !(isFirst && state == .hidden)
        // The header is one VoiceOver element, so the pill is offered as a custom action.
        accessibilityCustomActions =
            state == .hidden
            ? nil
            : [
                UIAccessibilityCustomAction(name: state == .deselect ? "Deselect all" : "Select all") { [weak self] _ in
                    self?.onSelectAll?()
                    return true
                }
            ]
        setNeedsLayout()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func tapped() { onTap?() }

    override func accessibilityActivate() -> Bool {
        onTap?()
        return onTap != nil
    }

    /// `word` is the huge thin word (a month or a year); `lead` goes bold before the count (a month's year; none on Years).
    func configure(
        word text: String, lead: String?, count: Int, first: Bool, direction: CGFloat,
        hint hintText: String = "tap the month to jump"
    ) {
        size = MosaicGeometry.wordSize(first: first)
        self.direction = direction
        word.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: .thin),
                .kern: -size * 0.045,
                .foregroundColor: UIColor.white,
            ])
        let noun = count == 1 ? "photo" : "photos"
        let line = NSMutableAttributedString()
        if let lead {
            line.append(
                NSAttributedString(
                    string: lead,
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold),
                        .foregroundColor: UIColor.white,
                    ]))
            line.append(
                NSAttributedString(
                    string: " · \(count.formatted()) \(noun)",
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium),
                        .foregroundColor: UIColor.white.withAlphaComponent(0.72),
                    ]))
        } else {
            line.append(
                NSAttributedString(
                    string: count.formatted(),
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold),
                        .foregroundColor: UIColor.white,
                    ]))
            line.append(
                NSAttributedString(
                    string: " \(noun)",
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium),
                        .foregroundColor: UIColor.white.withAlphaComponent(0.72),
                    ]))
        }
        info.attributedText = line
        isFirst = first
        hint.text = hintText
        hint.isHidden = !first
        accessibilityLabel = "\(text.capitalized)\(lead.map { " \($0)" } ?? ""), \(count.formatted()) \(noun)"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = word.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: size * 2))
        let h = ceil(w.height)
        word.transform = .identity
        word.frame = CGRect(x: 14 - size * 0.05, y: 20 + (size - h) / 2, width: ceil(w.width), height: h)
        info.frame = CGRect(x: 14, y: 20 + size + 2, width: bounds.width * 0.6, height: 24)
        hint.frame = CGRect(x: bounds.width * 0.4, y: 20 + size + 2, width: bounds.width * 0.6 - 14, height: 24)
        let pill = selectAll.sizeThatFits(CGSize(width: 200, height: 40))
        let ph = max(32, ceil(pill.height))
        selectAll.frame = CGRect(
            x: bounds.width - 14 - ceil(pill.width), y: 20 + size + 2 + 12 - ph / 2, width: ceil(pill.width), height: ph
        )
        applyParallax()
    }

    private var shift: CGFloat = 0

    /// `minY` is the header's top edge relative to the top of the view.
    func setParallax(minY: CGFloat, enabled: Bool) {
        let dx = enabled ? MosaicParallax.shift(minY: minY, direction: direction) : 0
        guard dx != shift else { return }
        shift = dx
        applyParallax()
    }

    private func applyParallax() { word.transform = CGAffineTransform(translationX: shift, y: 0) }

    override func prepareForReuse() {
        super.prepareForReuse()
        onTap = nil
        onSelectAll = nil
        shift = 0
    }
}

// MARK: - Hero

/// The 3×3 tile of a month: it shows one of up to three photos and crossfades to the next on the controller's timer.
final class MosaicHeroView: UICollectionReusableView {
    static let reuseID = "MosaicHeroView"
    private let imageView = UIImageView()
    private let chip = UIView()
    private let star = CAShapeLayer()
    private let countLabel = UILabel()
    private var task: Task<Void, Never>?
    private(set) var bucketID: String?
    private(set) var picks: [Asset] = []
    private(set) var index = 0
    private var shownID: String?
    private let phoneBadge = LibraryBadge()
    private let selectionOverlay = LibrarySelectionOverlay()
    var onTap: ((Asset) -> Void)?
    /// Starts select mode with the photo on show (VoiceOver's "Select" action).
    var onSelect: ((Asset) -> Void)?
    /// Selected state of the photo on show: nil outside select mode.
    var selectionState: (Asset) -> Bool? = { _ in nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = ZoomLevel.months.tileRadius
        addSubview(imageView)
        chip.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        chip.layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        chip.layer.borderWidth = 0.5
        chip.isUserInteractionEnabled = false
        star.fillColor = UIColor.white.cgColor
        star.path = FourPointStar().path(in: CGRect(x: 0, y: 0, width: 10, height: 10)).cgPath
        chip.layer.addSublayer(star)
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        countLabel.textColor = .white
        chip.addSubview(countLabel)
        addSubview(chip)
        phoneBadge.set(symbol: Asset.notUploadedSymbol, text: nil)
        phoneBadge.isHidden = true
        addSubview(phoneBadge)
        addSubview(selectionOverlay)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        accessibilityTraits = .button
    }

    /// The photo on show.
    var shown: Asset? { picks.indices.contains(index) ? picks[index] : nil }

    /// Redraws the selection mark for the photo on show (the pick changes on the timer, the selection on taps).
    func refreshSelection(animated: Bool) {
        guard let shown else {
            selectionOverlay.set(nil, radius: ZoomLevel.months.tileRadius, animated: false)
            return
        }
        let state = selectionState(shown)
        selectionOverlay.set(state, radius: ZoomLevel.months.tileRadius, animated: animated)
        accessibilityTraits = state == true ? [.button, .selected] : .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func tapped() {
        guard picks.indices.contains(index) else { return }
        onTap?(picks[index])
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard let shown, let onSelect, selectionState(shown) == nil else { return nil }
            return [
                UIAccessibilityCustomAction(name: "Select") { _ in
                    onSelect(shown); return true
                }
            ]
        }
        set {}
    }

    override func accessibilityActivate() -> Bool {
        guard picks.indices.contains(index) else { return false }
        onTap?(picks[index])
        return true
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        bucketID = nil
        picks = []
        shownID = nil
        imageView.image = nil
        onTap = nil
        selectionOverlay.set(nil, radius: ZoomLevel.months.tileRadius, animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        selectionOverlay.frame = bounds
        phoneBadge.frame = CGRect(
            origin: CGPoint(
                x: bounds.width - 8 - phoneBadge.fitted.width, y: bounds.height - 8 - phoneBadge.fitted.height),
            size: phoneBadge.fitted)
        phoneBadge.layer.cornerRadius = phoneBadge.fitted.height / 2
        let label = countLabel.sizeThatFits(CGSize(width: 200, height: 40))
        let w = ceil(8 + 10 + 4 + label.width + 8)
        let h = ceil(label.height + 8)
        chip.frame = CGRect(x: 8, y: bounds.height - 8 - h, width: w, height: h)
        chip.layer.cornerRadius = h / 2
        star.frame = CGRect(x: 8, y: (h - 10) / 2, width: 10, height: 10)
        countLabel.frame = CGRect(x: 22, y: 4, width: ceil(label.width), height: ceil(label.height))
    }

    /// A hero whose month isn't loaded yet: an empty tile of the right size.
    func showPlaceholder() {
        task?.cancel()
        task = nil
        bucketID = nil
        picks = []
        shownID = nil
        imageView.image = nil
        imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        chip.isHidden = true
        phoneBadge.isHidden = true
        selectionOverlay.set(nil, radius: ZoomLevel.months.tileRadius, animated: false)
        isAccessibilityElement = false
    }

    func configure(bucketID: String, title: String, picks: [Asset], count: Int, index: Int, pipeline: ImagePipeline) {
        self.bucketID = bucketID
        self.picks = picks
        self.index = min(index, max(0, picks.count - 1))
        countLabel.text = count.formatted()
        chip.isHidden = false
        isAccessibilityElement = true
        accessibilityLabel = "Highlights of \(title), \(picks.count) \(picks.count == 1 ? "photo" : "photos")"
        setNeedsLayout()
        refreshSelection(animated: false)
        show(picks[self.index], pipeline: pipeline, fade: 0)
    }

    /// Crossfades to the next pick (0.8 s, `HeroClock.fade`).
    func advance(pipeline: ImagePipeline) {
        guard picks.count > 1 else { return }
        index = (index + 1) % picks.count
        refreshSelection(animated: false)
        show(picks[index], pipeline: pipeline, fade: HeroClock.fade)
    }

    private func show(_ asset: Asset, pipeline: ImagePipeline, fade: Double) {
        let id = asset.id
        task?.cancel()
        task = nil
        shownID = id
        phoneBadge.isHidden = !asset.isOnlyOnPhone
        if let hit = pipeline.cached(id, .preview) {
            imageView.backgroundColor = nil
            set(hit, fade: fade)
            return
        }
        if let thumb = pipeline.cached(id, .thumbnail) {
            imageView.backgroundColor = nil
            set(thumb, fade: fade)
        } else if fade == 0 || imageView.image == nil {
            imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
            imageView.image = asset.thumbhash.flatMap { LibraryThumbhashCache.image($0) }
        }
        task = Task { [weak self] in
            for delay in [0, 500, 2000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                if Task.isCancelled { return }
                guard let img = try? await pipeline.image(id, .preview), !Task.isCancelled else { continue }
                guard let self, self.shownID == id else { return }
                self.imageView.backgroundColor = nil
                self.set(img, fade: fade == 0 ? 0.15 : fade)
                return
            }
        }
    }

    private func set(_ image: UIImage, fade: Double) {
        guard fade > 0, window != nil else {
            imageView.image = image
            return
        }
        UIView.transition(with: imageView, duration: fade, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.imageView.image = image
        }
    }
}

#if DEBUG
import SwiftUI
import UIKit

// A debug-only prototype: the All photos grid in `UICollectionView`s, with a "glass depth" pinch.
//
// The question it answers: does a pinch where every level is a pane of glass feel better than the SwiftUI grid's
// step-by-step zoom? While the fingers move, the current grid scales under them and fades out, and the next
// level's grid (already laid out and anchored on the same photo) fades in behind it. Tiles never travel between
// positions. One pinch goes Days -> Months -> Years, and back; past either end it stops.
//
// Rules the code keeps:
// - One collection view per level, each with its own fixed flow layout. No layout transitions anywhere.
// - During a pinch a view only gets a `transform` and an `alpha`; `contentOffset` is set once when a neighbor
//   is prepared and once when a pane takes over, so a frame costs O(1), never O(library).
// - Sections are never reloaded during a pinch; store changes wait until it ends.

// MARK: - Levels

/// The three levels, most zoomed in first. A level's index in this list is the index of its collection view.
enum PinchLevels {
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
final class PinchFlowLayout: UICollectionViewFlowLayout {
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
        let header = level == .years ? PinchLevels.yearHeaderHeight : PinchLevels.headerHeight(columns: columns)
        headerReferenceSize = CGSize(width: width, height: header)
        sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
        sectionHeadersPinToVisibleBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

// MARK: - Views

/// One photo: a thumbhash or neutral placeholder, then the thumbnail.
final class PinchCell: UICollectionViewCell {
    static let reuseID = "PinchCell"
    private let imageView = UIImageView()
    private var task: Task<Void, Never>?
    private(set) var assetID: String?
    private var maxPixel: Int?
    private var radius: CGFloat = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)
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
    }

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        // The corner radius follows the live tile size, so it eases through the steps.
        let r = min(14, max(2, layoutAttributes.size.width * 0.06))
        if abs(r - radius) > 0.25 {
            radius = r
            imageView.layer.cornerRadius = r
        }
    }

    /// Shows a placeholder for a photo that isn't loaded yet.
    func showPlaceholder() {
        task?.cancel()
        task = nil
        assetID = nil
        imageView.image = nil
        imageView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        isAccessibilityElement = false
    }

    func configure(_ asset: Asset, pipeline: ImagePipeline, maxPixel: Int?) {
        isAccessibilityElement = true
        accessibilityLabel = asset.accessibilityLabel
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
            imageView.image = asset.thumbhash.flatMap { PinchThumbhashCache.image($0) }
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
@MainActor enum PinchThumbhashCache {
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
final class PinchHeader: UICollectionReusableView {
    static let reuseID = "PinchHeader"
    private let label = UILabel()
    private var fontSize: CGFloat = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textColor = .white
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .header
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var title = "" {
        didSet {
            label.text = title
            accessibilityLabel = title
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
final class PinchMonthPill: UIView {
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

// MARK: - Scrubber state

/// What the SwiftUI scrubber overlay needs from the controller, and the one call back into it.
@MainActor @Observable final class PinchScrubberState {
    /// The month at the top of the current view.
    var currentBucketID: String?
    /// A finger is dragging or flinging the grid.
    var scrolling = false
    /// A finger is on the scrubber.
    var scrubbing = false
    /// A pinch (or its settle) is running: the scrubber hides.
    var pinching = false
    /// The Years level is showing: the lens names only the year.
    var yearLens = false
    var onScrub: (TimelineBucket, Double) -> Void = { _, _ in }
}

// MARK: - Controller

@MainActor final class PinchGridController: UIViewController {
    private var session: Session
    private var router: Router
    var onLevelChange: (ZoomLevel) -> Void = { _ in }
    var initialLevel = ZoomLevel.months
    var bottomInset: CGFloat = 130 {
        didSet {
            for cv in views {
                cv.contentInset.bottom = bottomInset
                cv.verticalScrollIndicatorInsets.bottom = bottomInset
            }
        }
    }

    private var store: TimelineStore { session.timeline }

    // Data snapshot: fixed while a pinch runs.
    private var sectionIDs: [String] = []
    private var counts: [Int] = []
    private var versions: [Int] = []
    /// Years has one section per year, its months' photos running on without a break. A year section's items map to
    /// months through these (built once per snapshot, O(months)); other levels have one section per month.
    private var yearOfMonth: [Int] = []
    private var offsetInYear: [Int] = []
    private var groupYears: [Int] = []
    private var groupFirstMonth: [Int] = []
    private var groupOffsets: [[Int]] = []
    private var groupCounts: [Int] = []
    private let pill = PinchMonthPill()
    private var storeIsDirty = false

    // The Months mosaic. A month's hero takes one photo out of the cell flow; `infos` says which.
    private struct MosaicInfo {
        let version: Int
        let columns: Int
        /// The month has a hero (an unloaded month assumes one, as the placeholders of `GridLayout` do).
        let hero: Bool
        /// Index in the month's assets of the hero's first pick (the photo that isn't a cell).
        let heroIndex: Int
        let leading: Bool
        let picks: [Asset]
    }
    private let mosaic = MosaicModel()
    private var infos: [MosaicInfo] = []
    private var infoCache: [String: MosaicInfo] = [:]
    /// Which pick each hero shows, by bucket id (absent: the first).
    private var heroShown: [String: Int] = [:]
    private var heroTask: Task<Void, Never>?
    var onOpenJumpList: (String?) -> Void = { _ in }

    /// One collection view per level (`PinchLevels.order`). Only `current` is visible at rest.
    private var views: [UICollectionView] = []
    private var layouts: [UICollectionViewLayout] = []
    /// Tile side per level (the layouts differ in type, so the pinch reads sizes from here).
    private var tileSides: [CGFloat] = []
    /// Neighbors whose data changed while hidden; they reload before they show.
    private var stale = [Bool](repeating: false, count: PinchLevels.order.count)
    private var layoutWidth: CGFloat = 0
    private var isRegular = false
    private var didSetUp = false
    /// The settled level (index into `PinchLevels.order`).
    private var cur = 1 { didSet { scrubberState.yearLens = PinchLevels.order[cur] == .years } }
    private var current: UICollectionView { views[cur] }
    private let scrubberState: PinchScrubberState
    /// The month section last published as `currentBucketID`, so scrolling only publishes when the month changes.
    private var lastTopSection = -1

    // Pinch state.
    private var pinch: UIPinchGestureRecognizer!
    private var base: CGFloat = 1
    private var isPinching = false
    private var viewportPoint = CGPoint.zero
    private var pinchY: CGFloat = 0
    private var step: Step?
    private var t: CGFloat = 0
    private var settle: Settle?
    private var isCrossfading = false

    private var isBusy: Bool { isPinching || step != nil || settle != nil || isCrossfading }

    /// One step from the current pane (A) to its neighbor (B).
    private struct Step {
        let from: Int
        let to: Int
        let grab: CGPoint
        /// The grabbed point of the anchor photo, in content coordinates of A and of B.
        let pointInFrom: CGPoint
        let pointInTo: CGPoint
        /// Where the grabbed point sits on screen horizontally at t = 0 and t = 1.
        let x0: CGFloat
        let x1: CGFloat
        /// Tile size of B over tile size of A.
        let r: CGFloat
        var isZoomIn: Bool { r > 1 }
    }

    // Loading.
    private var wanted = Set<Int>()
    private var loadTask: Task<Void, Never>?
    private struct PrefetchKey: Hashable { let level: Int; let section: Int; let item: Int }
    private var prefetchTasks: [PrefetchKey: Task<Void, Never>] = [:]
    private var titles: [String: String] = [:]
    private let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return f
    }()

    init(session: Session, router: Router, scrubber: PinchScrubberState) {
        self.session = session
        self.router = router
        self.scrubberState = scrubber
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        cur = PinchLevels.order.firstIndex(of: initialLevel) ?? 1
        for index in PinchLevels.order.indices {
            let cv = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewFlowLayout())
            cv.tag = index
            cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cv.backgroundColor = .clear
            cv.contentInsetAdjustmentBehavior = .never
            cv.contentInset.bottom = bottomInset
            cv.verticalScrollIndicatorInsets.bottom = bottomInset
            // The timeline scrubber is the only scroll handle (UIKit's indicator becomes draggable on long content).
            cv.showsVerticalScrollIndicator = false
            cv.alwaysBounceVertical = true
            cv.register(PinchCell.self, forCellWithReuseIdentifier: PinchCell.reuseID)
            if PinchLevels.order[index] == .months {
                cv.register(PinchMosaicHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PinchMosaicHeader.reuseID)
                cv.register(PinchHeroView.self, forSupplementaryViewOfKind: MosaicLayout.heroKind, withReuseIdentifier: PinchHeroView.reuseID)
            } else {
                cv.register(PinchHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PinchHeader.reuseID)
            }
            cv.delegate = self
            cv.prefetchDataSource = self
            cv.isPrefetchingEnabled = true
            cv.isHidden = index != cur
            views.append(cv)
            view.addSubview(cv)
        }
        scrubberState.onScrub = { [weak self] bucket, fraction in self?.scrub(to: bucket, fraction: fraction) }
        applySnapshot(reload: false)
        // Hidden neighbors get their data source when first shown, so they do no work until then.
        current.dataSource = self
        view.bringSubviewToFront(current)

        pill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pill)
        NSLayoutConstraint.activate([
            pill.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            pill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])

        pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        view.addGestureRecognizer(pinch)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        guard width > 0, !isBusy else { return }
        let regular = traitCollection.horizontalSizeClass == .regular
        if !didSetUp || abs(width - layoutWidth) > 0.5 || regular != isRegular {
            didSetUp = true
            isRegular = regular
            installLayouts(width: width)
            honorMonthRequest()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopHeroTimer()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startHeroTimer()
        Task { [weak self] in
            guard let self else { return }
            if !store.listLoaded { await store.loadList() }
            if let first = store.buckets.first { store.ensureLoaded(first) }
        }
    }

    private func installLayouts(width: CGFloat) {
        layoutWidth = width
        let scale = view.window?.screen.scale ?? traitCollection.displayScale
        tileSides = PinchLevels.order.map { PinchFlowLayout.tileSide(level: $0, regular: isRegular, width: width, scale: scale) }
        rebuildMosaic()
        layouts = PinchLevels.order.enumerated().map { index, level in
            if level == .months {
                let columns = level.columns(regular: isRegular)
                return MosaicLayout(model: mosaic, geometry: MosaicGeometry(columns: columns, tile: tileSides[index], gap: level.spacing))
            }
            return PinchFlowLayout(level: level, regular: isRegular, width: width, scale: scale)
        }
        for (index, cv) in views.enumerated() {
            cv.setCollectionViewLayout(layouts[index], animated: false)
        }
    }

    // MARK: Store

    func update(session: Session, router: Router) {
        self.session = session
        self.router = router
        storeChanged()
        if router.allPhotosMonth != nil {
            // Not inside the SwiftUI update that called this: the request is cleared once it is honored.
            DispatchQueue.main.async { [weak self] in self?.honorMonthRequest() }
        }
    }

    /// Called whenever `TimelineStore.revision` changes. Reloads only the sections that changed, and never during a pinch.
    func storeChanged() {
        guard isViewLoaded else { return }
        if isBusy {
            storeIsDirty = true
            return
        }
        applySnapshot(reload: true)
    }

    private func applySnapshot(reload: Bool) {
        storeIsDirty = false
        let buckets = store.buckets
        let newIDs = buckets.map(\.id)
        let newCounts = buckets.map(\.count)
        let newVersions = buckets.map(\.version)
        let sameShape = newIDs == sectionIDs
        var changed = IndexSet()
        var countChanged = false
        if sameShape {
            for i in newIDs.indices where newVersions[i] != versions[i] || newCounts[i] != counts[i] {
                changed.insert(i)
                if newCounts[i] != counts[i] { countChanged = true }
            }
        }
        let oldShapes = mosaic.months
        sectionIDs = newIDs
        counts = newCounts
        versions = newVersions
        buildYearGroups(years: buckets.map(\.year))
        rebuildMosaic()
        guard reload, !views.isEmpty else { return }
        for index in views.indices where index != cur && views[index].dataSource != nil { stale[index] = true }
        if !sameShape || (isMonths(cur) && mosaic.months != oldShapes) {
            // Months re-lays out arithmetically in O(months); a month that loads can change its hero and cell count.
            UIView.performWithoutAnimation { current.reloadData() }
        } else if !changed.isEmpty {
            if countChanged && !isMonths(cur) {
                let sections = PinchLevels.order[cur] == .years ? IndexSet(changed.map { yearOfMonth[$0] }) : changed
                UIView.performWithoutAnimation { current.reloadSections(sections) }
            } else {
                // Same sizes: refill only the visible cells of the months that changed, so a month that finishes
                // loading while scrubbing doesn't rebuild every visible cell of its year.
                refreshVisible(months: changed)
            }
        }
        updateTopMonth(force: true)
        honorMonthRequest()
    }

    /// Reconfigures the visible cells (and on Months the visible heroes) that show photos of `months`.
    private func refreshVisible(months: IndexSet) {
        let cv = current
        let level = cur
        let paths = cv.indexPathsForVisibleItems.filter { monthPath($0, level: level).map { months.contains($0.section) } ?? false }
        if !paths.isEmpty { UIView.performWithoutAnimation { cv.reconfigureItems(at: paths) } }
        guard isMonths(level) else { return }
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) where months.contains(path.section) {
            guard let hero = cv.supplementaryView(forElementKind: MosaicLayout.heroKind, at: path) as? PinchHeroView else { continue }
            configureHero(hero, section: path.section)
        }
    }

    private func buildYearGroups(years: [Int]) {
        yearOfMonth = []; offsetInYear = []; groupYears = []; groupFirstMonth = []; groupOffsets = []; groupCounts = []
        for (month, year) in years.enumerated() {
            if groupYears.last != year {
                groupYears.append(year)
                groupFirstMonth.append(month)
                groupOffsets.append([])
                groupCounts.append(0)
            }
            let g = groupYears.count - 1
            yearOfMonth.append(g)
            offsetInYear.append(groupCounts[g])
            groupOffsets[g].append(groupCounts[g])
            groupCounts[g] += counts[month]
        }
    }

    /// Rebuilds the Months mosaic's per-month shapes. A month's picks are computed once per bucket version.
    private func rebuildMosaic() {
        let columns = ZoomLevel.months.columns(regular: isRegular)
        let beside = GridLayout.heroBesideCount(columns: columns)
        var live = Set<String>()
        var out: [MosaicInfo] = []
        out.reserveCapacity(sectionIDs.count)
        for (s, id) in sectionIDs.enumerated() {
            live.insert(id)
            if let hit = infoCache[id], hit.version == versions[s], hit.columns == columns {
                out.append(hit)
                continue
            }
            let info = makeMosaicInfo(id, version: versions[s], count: counts[s], columns: columns, beside: beside)
            infoCache[id] = info
            out.append(info)
        }
        if infoCache.count > live.count { infoCache = infoCache.filter { live.contains($0.key) } }
        infos = out
        mosaic.set(zip(out, counts).map { info, count in
            MosaicMonthShape(items: info.hero ? max(0, count - 1) : count, hero: info.hero, leading: info.leading)
        })
    }

    private func makeMosaicInfo(_ id: String, version: Int, count: Int, columns: Int, beside: Int) -> MosaicInfo {
        let month = store.bucket(id).map { LocalClock.monthKey($0.date) % 100 } ?? 1
        guard columns >= 3 else { return MosaicInfo(version: version, columns: columns, hero: false, heroIndex: -1, leading: true, picks: []) }
        guard let assets = store.bucket(id)?.assets else {
            // Not loaded: reserve the hero's space, as the SwiftUI grid's placeholders do.
            return MosaicInfo(version: version, columns: columns, hero: count > 0, heroIndex: 0,
                              leading: MosaicHero.heroLeading(month: month), picks: [])
        }
        let picks = MosaicHero.picks(assets)
        guard let first = picks.first, let at = assets.firstIndex(where: { $0.id == first.id }) else {
            return MosaicInfo(version: version, columns: columns, hero: false, heroIndex: -1, leading: true, picks: [])
        }
        return MosaicInfo(version: version, columns: columns, hero: true, heroIndex: at,
                          leading: MosaicHero.heroLeading(month: month, besideFilled: assets.count - 1 >= beside), picks: picks)
    }

    private func isMonths(_ level: Int) -> Bool { PinchLevels.order[level] == .months }

    /// A level's index path as a (month section, item) path. On Months the hero's first pick isn't a cell, so cells
    /// after it are one ahead of their cell index.
    private func monthPath(_ path: IndexPath, level: Int) -> IndexPath? {
        if isMonths(level) {
            guard infos.indices.contains(path.section) else { return nil }
            let info = infos[path.section]
            return info.hero && path.item >= info.heroIndex ? IndexPath(item: path.item + 1, section: path.section) : path
        }
        guard PinchLevels.order[level] == .years else { return path }
        guard groupOffsets.indices.contains(path.section) else { return nil }
        let offsets = groupOffsets[path.section]
        // The last month whose offset is at or before the item (empty months share their successor's offset).
        var lo = 0, hi = offsets.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if offsets[mid] <= path.item { lo = mid } else { hi = mid - 1 }
        }
        return IndexPath(item: path.item - offsets[lo], section: groupFirstMonth[path.section] + lo)
    }

    /// Where a photo sits in a level: a cell, or (on Months) the hero's first pick, which has no cell.
    private enum Slot {
        case cell(IndexPath)
        case hero(section: Int)
    }

    /// A (month section, item) path as a slot in `level`.
    private func slot(_ month: IndexPath, level: Int) -> Slot? {
        if isMonths(level) {
            guard infos.indices.contains(month.section) else { return nil }
            let info = infos[month.section]
            guard info.hero else { return .cell(month) }
            if month.item == info.heroIndex { return .hero(section: month.section) }
            return .cell(IndexPath(item: month.item > info.heroIndex ? month.item - 1 : month.item, section: month.section))
        }
        guard PinchLevels.order[level] == .years else { return .cell(month) }
        guard yearOfMonth.indices.contains(month.section) else { return nil }
        return .cell(IndexPath(item: offsetInYear[month.section] + month.item, section: yearOfMonth[month.section]))
    }

    private func frame(of slot: Slot, in cv: UICollectionView) -> CGRect? {
        switch slot {
        case .cell(let path): cv.layoutAttributesForItem(at: path)?.frame
        case .hero(let section): layouts[cv.tag].layoutAttributesForSupplementaryView(ofKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: section))?.frame
        }
    }

    /// The photo under `content` (a point in the view's content coordinates), or the nearest visible one: its
    /// (month section, item) path and frame. On Months the hero counts.
    private func anchor(in cv: UICollectionView, at content: CGPoint) -> (month: IndexPath, frame: CGRect)? {
        let level = cv.tag
        if let mosaicLayout = layouts[level] as? MosaicLayout, let section = mosaicLayout.heroSection(at: content),
           infos.indices.contains(section), let f = frame(of: .hero(section: section), in: cv) {
            return (IndexPath(item: infos[section].heroIndex, section: section), f)
        }
        var path = cv.indexPathForItem(at: content)
        var best = CGFloat.greatestFiniteMagnitude
        var heroSection: Int?
        if path == nil {
            for p in cv.indexPathsForVisibleItems {
                guard let f = cv.layoutAttributesForItem(at: p)?.frame else { continue }
                let d = hypot(f.midX - content.x, f.midY - content.y)
                if d < best { best = d; path = p }
            }
            if isMonths(level) {
                for p in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) {
                    guard let f = frame(of: .hero(section: p.section), in: cv) else { continue }
                    let d = hypot(f.midX - content.x, f.midY - content.y)
                    if d < best { best = d; heroSection = p.section }
                }
            }
        }
        if let heroSection, infos.indices.contains(heroSection), let f = frame(of: .hero(section: heroSection), in: cv) {
            return (IndexPath(item: infos[heroSection].heroIndex, section: heroSection), f)
        }
        guard let path, let f = cv.layoutAttributesForItem(at: path)?.frame, let month = monthPath(path, level: level) else { return nil }
        return (month, f)
    }

    // MARK: Loading

    /// Asks for the months near `sections`, at most once per 120 ms burst.
    private func want(sections: some Sequence<Int>) {
        wanted.formUnion(sections)
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled else { return }
            let sections = wanted
            wanted.removeAll()
            loadTask = nil
            let ids = sectionIDs
            for s in sections where ids.indices.contains(s) {
                store.ensureLoaded(around: s, radius: 1)
            }
        }
    }

    private func maxPixel(forLevel index: Int) -> Int? { PinchLevels.order[index].thumbnailMaxPixel }

    private func title(forSection section: Int) -> String {
        let id = sectionIDs[section]
        if let hit = titles[id] { return hit }
        guard let bucket = store.bucket(id) else { return "" }
        let text = monthFormatter.string(from: bucket.date)
        titles[id] = text
        return text
    }

    private func asset(at levelPath: IndexPath, in cv: UICollectionView) -> Asset? {
        guard let path = monthPath(levelPath, level: cv.tag), sectionIDs.indices.contains(path.section), let bucket = store.bucket(sectionIDs[path.section]),
              let assets = bucket.assets, assets.indices.contains(path.item) else { return nil }
        return assets[path.item]
    }

    // MARK: Month requests

    /// Scrolls the Months grid to the month `router.allPhotosMonth` names (or the nearest month with photos), then clears it.
    /// The request stays pending until the library has sections.
    private func honorMonthRequest() {
        guard didSetUp, !isBusy, let month = router.allPhotosMonth, !sectionIDs.isEmpty else { return }
        let months = PinchLevels.order.firstIndex(of: .months) ?? 1
        if cur != months { show(level: months) }
        let keys = store.buckets.map { LocalClock.monthKey($0.date) }
        guard let key = MonthJump.nearest(to: LocalClock.monthKey(month), in: keys), let section = keys.firstIndex(of: key) else { return }
        router.allPhotosMonth = nil
        let cv = current
        cv.layoutIfNeeded()
        let header = layouts[cur].layoutAttributesForSupplementaryView(ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))
        let y = header?.frame.minY ?? 0
        cv.contentOffset = CGPoint(x: 0, y: min(max(y, -cv.contentInset.top), maxOffsetY(of: cv)))
        want(sections: [section])
    }

    /// Makes `index` the visible level without animation.
    private func show(level index: Int) {
        let cv = prepare(level: index)
        cv.isHidden = false
        cv.alpha = 1
        cv.transform = .identity
        view.bringSubviewToFront(cv)
        for (i, other) in views.enumerated() where i != index { other.isHidden = true }
        cur = index
        onLevelChange(PinchLevels.order[index])
    }

    /// Gives a hidden level its data (or refreshes stale data) and lays it out.
    @discardableResult
    private func prepare(level index: Int) -> UICollectionView {
        let cv = views[index]
        cv.layer.removeAllAnimations()
        if cv.dataSource == nil {
            cv.dataSource = self
        } else if stale[index] {
            cv.reloadData()
        }
        stale[index] = false
        cv.frame = view.bounds
        cv.layoutIfNeeded()
        return cv
    }

    private func maxOffsetY(of cv: UICollectionView) -> CGFloat {
        max(-cv.contentInset.top, cv.contentSize.height - cv.bounds.height + cv.contentInset.bottom)
    }

    // MARK: Pinch

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began: began(g)
        case .changed: changed(g)
        case .ended, .cancelled, .failed: ended(g)
        default: break
        }
    }

    private func began(_ g: UIPinchGestureRecognizer) {
        while settle != nil { finishSettleNow() }
        guard !isCrossfading else { return }
        isPinching = true
        scrubberState.pinching = true
        scrubberState.scrolling = false
        // Stop any scroll deceleration and keep the scroll pan from fighting the pinch.
        current.setContentOffset(current.contentOffset, animated: false)
        for cv in views { cv.panGestureRecognizer.isEnabled = false }
        base = g.scale
        track(g)
    }

    private func track(_ g: UIPinchGestureRecognizer) {
        viewportPoint = g.location(in: view)
        pinchY = viewportPoint.y
    }

    private func changed(_ g: UIPinchGestureRecognizer) {
        guard isPinching, !isCrossfading else { return }
        track(g)
        if UIAccessibility.isReduceMotionEnabled { changedWithoutMotion(g); return }
        drive(scale: g.scale)
    }

    /// Turns the pinch scale into progress through the current step, handing over to the next step when one completes.
    private func drive(scale: CGFloat) {
        for _ in 0..<4 {
            let s = scale / base
            if abs(s - 1) < 0.002 {
                if step != nil { apply(progress: 0) }
                return
            }
            let zoomIn = s > 1
            if let st = step, st.isZoomIn != zoomIn { cancelStep() }
            if step == nil, !beginStep(zoomIn: zoomIn) {
                // The end of the range, or no photo to anchor on: rebase so reversing responds at once.
                base = scale
                return
            }
            guard let st = step else { return }
            let raw = st.r > 1 ? (s - 1) / (st.r - 1) : (1 - s) / (1 - st.r)
            let p = min(1, max(0, raw))
            apply(progress: p)
            if p < 1 { return }
            completeStep()
            base *= st.r
        }
    }

    /// Picks the anchor photo under the fingers in the current pane and prepares the neighbor behind it.
    private func beginStep(zoomIn: Bool) -> Bool {
        let from = cur
        let to = zoomIn ? from - 1 : from + 1
        guard PinchLevels.order.indices.contains(to) else { return false }
        let a = views[from]
        a.layer.removeAllAnimations()
        a.alpha = 1
        a.transform = .identity
        let content = CGPoint(x: viewportPoint.x + a.contentOffset.x, y: viewportPoint.y + a.contentOffset.y)
        guard let found = anchor(in: a, at: content), found.frame.width > 0 else { return false }
        let fa = found.frame
        let grab = CGPoint(x: min(1, max(0, (content.x - fa.minX) / fa.width)), y: min(1, max(0, (content.y - fa.minY) / fa.height)))
        let pointInFrom = CGPoint(x: fa.minX + grab.x * fa.width, y: fa.minY + grab.y * fa.height)

        let anchorPath = found.month
        guard let slotInB = slot(anchorPath, level: to) else { return false }
        showPill(title(forSection: anchorPath.section))

        // Place B so the anchor photo sits under the fingers, then show it behind A.
        let b = prepare(level: to)
        guard let fb = frame(of: slotInB, in: b), fb.width > 0 else { return false }
        let pointInTo = CGPoint(x: fb.minX + grab.x * fb.width, y: fb.minY + grab.y * fb.height)
        b.transform = .identity
        b.alpha = 0
        b.contentOffset = CGPoint(x: 0, y: min(max(pointInTo.y - viewportPoint.y, -b.contentInset.top), maxOffsetY(of: b)))
        b.isHidden = false
        view.insertSubview(b, belowSubview: a)
        step = Step(from: from, to: to, grab: grab, pointInFrom: pointInFrom, pointInTo: pointInTo,
                    x0: viewportPoint.x, x1: pointInTo.x, r: tileSides[to] / tileSides[from])
        apply(progress: 0)
        return true
    }

    /// The transform that scales a pane by `k` about the grabbed point and puts that point at `target` on screen.
    private func paneTransform(_ pane: UICollectionView, k: CGFloat, point: CGPoint, target: CGPoint) -> CGAffineTransform {
        let c = CGPoint(x: pane.bounds.width / 2, y: pane.bounds.height / 2)
        let s = CGPoint(x: point.x - pane.contentOffset.x, y: point.y - pane.contentOffset.y)
        return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: target.x - c.x - k * (s.x - c.x), ty: target.y - c.y - k * (s.y - c.y))
    }

    private func smooth(_ x: CGFloat) -> CGFloat { x * x * (3 - 2 * x) }

    /// Sets both panes for progress `p` (0...1): the only per-frame work of a pinch.
    private func apply(progress p: CGFloat) {
        guard let st = step else { return }
        t = p
        let target = CGPoint(x: st.x0 + (st.x1 - st.x0) * p, y: pinchY)
        // The apparent tile size follows the fingers geometrically; each pane scales to match it.
        let k = pow(st.r, p)
        let a = views[st.from]
        a.transform = paneTransform(a, k: k, point: st.pointInFrom, target: target)
        a.alpha = 1 - smooth(p)
        let b = views[st.to]
        b.transform = paneTransform(b, k: k / st.r, point: st.pointInTo, target: target)
        b.alpha = min(1, 1.15 * smooth(p))
    }

    /// Puts `pane`'s content offset where the grabbed point lands on screen at `y`, keeping what the eye sees. Where the
    /// offset can't go that far (the ends of the library), the leftover shift eases out.
    private func fold(_ pane: UICollectionView, point: CGPoint, y: CGFloat) {
        let want = point.y - y
        let clamped = min(max(want, -pane.contentInset.top), maxOffsetY(of: pane))
        pane.transform = .identity
        pane.contentOffset = CGPoint(x: 0, y: clamped)
        let leftover = clamped - want
        guard abs(leftover) > 0.5 else { return }
        pane.transform = CGAffineTransform(translationX: 0, y: leftover)
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { pane.transform = .identity }
    }

    /// B becomes the current pane. Nothing is torn down: only which view is current changes.
    private func completeStep() {
        guard let st = step else { return }
        let a = views[st.from], b = views[st.to]
        fold(b, point: st.pointInTo, y: pinchY)
        b.alpha = 1
        a.isHidden = true
        a.alpha = 1
        a.transform = .identity
        view.bringSubviewToFront(b)
        step = nil
        t = 0
        cur = st.to
        Haptics.tap()
    }

    /// Back to A: hides B and lets A keep any pan the fingers added.
    private func cancelStep() {
        guard let st = step else { return }
        let a = views[st.from]
        fold(a, point: st.pointInFrom, y: pinchY)
        a.alpha = 1
        let b = views[st.to]
        b.isHidden = true
        b.alpha = 1
        b.transform = .identity
        step = nil
        t = 0
    }

    private func ended(_ g: UIPinchGestureRecognizer) {
        guard isPinching else { return }
        isPinching = false
        for cv in views { cv.panGestureRecognizer.isEnabled = true }
        // A Reduce Motion crossfade finishes the gesture itself when it completes.
        if isCrossfading { return }
        guard let st = step else {
            finishGesture()
            return
        }
        let sameWay = (g.velocity > 0) == st.isZoomIn
        let finish = t > 0.5 || (sameWay && abs(g.velocity) > 1 && t > 0.1)
        startSettle(to: finish ? 1 : 0) { [weak self] in self?.settled(finish: finish) }
    }

    private func settled(finish: Bool) {
        if finish { completeStep() } else { cancelStep() }
        finishGesture()
    }

    private func finishGesture() {
        step = nil
        t = 0
        hidePill()
        scrubberState.pinching = false
        updateTopMonth(force: true)
        onLevelChange(PinchLevels.order[cur])
        if storeIsDirty { applySnapshot(reload: true) }
        honorMonthRequest()
    }

    // MARK: Scrubber

    /// The month section at the top edge of `cv`, from the layout's attributes for a thin strip (O(rows in the strip)).
    private func topMonthSection(of cv: UICollectionView) -> Int? {
        guard layouts.indices.contains(cv.tag), cv.bounds.width > 0 else { return nil }
        let years = PinchLevels.order[cv.tag] == .years
        let strip = CGRect(x: 0, y: cv.contentOffset.y, width: cv.bounds.width, height: 8)
        guard let attributes = layouts[cv.tag].layoutAttributesForElements(in: strip) else { return nil }
        var best: Int?
        for a in attributes {
            let month: Int?
            if a.representedElementCategory == .supplementaryView {
                month = years ? (groupFirstMonth.indices.contains(a.indexPath.section) ? groupFirstMonth[a.indexPath.section] : nil) : a.indexPath.section
            } else {
                month = monthPath(a.indexPath, level: cv.tag)?.section
            }
            if let month, month < (best ?? Int.max) { best = month }
        }
        return best
    }

    /// Publishes the top month to the scrubber, only when it changed (or `force`).
    private func updateTopMonth(force: Bool = false) {
        guard didSetUp, !isBusy || force, !sectionIDs.isEmpty, let section = topMonthSection(of: current), sectionIDs.indices.contains(section) else { return }
        guard force || section != lastTopSection else { return }
        lastTopSection = section
        if scrubberState.currentBucketID != sectionIDs[section] { scrubberState.currentBucketID = sectionIDs[section] }
    }

    /// Scrolls the current view to `bucket` at `fraction` through it (Years: the item offset inside the year section), without animation.
    private func scrub(to bucket: TimelineBucket, fraction: Double) {
        guard didSetUp, !isBusy, let month = sectionIDs.firstIndex(of: bucket.id) else { return }
        store.ensureLoaded(around: month, radius: 1)
        let cv = current
        cv.layoutIfNeeded()
        let layout = layouts[cur]
        let years = PinchLevels.order[cur] == .years
        let count = counts[month]
        let section = years ? yearOfMonth[month] : month
        var item: Int?
        if count > 1, fraction > 0.05 {
            item = Int(Double(count - 1) * min(1, fraction))
        } else if years, count > 0, offsetInYear[month] > 0 {
            item = 0
        }
        let y: CGFloat?
        if let item, let target = slot(IndexPath(item: item, section: month), level: cur) {
            y = frame(of: target, in: cv)?.minY
        } else {
            y = layout.layoutAttributesForSupplementaryView(ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))?.frame.minY
        }
        guard let y else { return }
        cv.contentOffset = CGPoint(x: 0, y: min(max(y, -cv.contentInset.top), maxOffsetY(of: cv)))
        lastTopSection = month
        scrubberState.currentBucketID = bucket.id
        want(sections: [month])
    }

    // MARK: Mosaic views

    private func mosaicHeader(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let header = cv.dequeueReusableSupplementaryView(ofKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PinchMosaicHeader.reuseID, for: path) as! PinchMosaicHeader
        guard sectionIDs.indices.contains(path.section), let bucket = store.bucket(sectionIDs[path.section]) else { return header }
        header.configure(month: LocalClock.string(bucket.date, .monthLong).lowercased(), year: String(LocalClock.year(bucket.date)),
                         count: bucket.count, first: path.section == 0, direction: LocalClock.monthKey(bucket.date) % 2 == 0 ? 1 : -1)
        header.onTap = { [weak self] in self?.openJumpList(from: bucket.id) }
        if let y = layouts[cv.tag].layoutAttributesForSupplementaryView(ofKind: UICollectionView.elementKindSectionHeader, at: path)?.frame.minY {
            header.setParallax(minY: y - cv.contentOffset.y, enabled: !UIAccessibility.isReduceMotionEnabled)
        }
        return header
    }

    private func heroView(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let view = cv.dequeueReusableSupplementaryView(ofKind: MosaicLayout.heroKind, withReuseIdentifier: PinchHeroView.reuseID, for: path) as! PinchHeroView
        configureHero(view, section: path.section)
        return view
    }

    private func configureHero(_ view: PinchHeroView, section: Int) {
        guard sectionIDs.indices.contains(section), infos.indices.contains(section) else { view.showPlaceholder(); return }
        let info = infos[section]
        let id = sectionIDs[section]
        guard !info.picks.isEmpty, let bucket = store.bucket(id) else {
            view.showPlaceholder()
            want(sections: [section])
            return
        }
        // Already showing these picks: leave it alone (no restart, no flash).
        if view.bucketID == id, view.picks.map(\.id) == info.picks.map(\.id) { return }
        session.pipeline.prefetch(info.picks.map(\.id), .preview)
        view.configure(bucketID: id, title: LocalClock.string(bucket.date, .monthLongYear), picks: info.picks, count: bucket.count,
                       index: heroShown[id] ?? 0, pipeline: session.pipeline)
        view.onTap = { [weak self] asset in self?.open(asset) }
    }

    private func open(_ asset: Asset) {
        guard !isBusy else { return }
        router.openViewer(asset, in: store.loadedAssets, followsTimeline: true)
    }

    /// The month word was tapped: open the jump list (a pinch never does).
    private func openJumpList(from bucketID: String) {
        guard !isBusy else { return }
        Haptics.tick()
        onOpenJumpList(scrubberState.currentBucketID ?? bucketID)
    }

    /// Slides each visible month word by its distance from the top (`MosaicParallax`): O(visible headers) per frame.
    private func updateParallax() {
        let cv = current
        let enabled = !UIAccessibility.isReduceMotionEnabled
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            guard let header = cv.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path) as? PinchMosaicHeader else { continue }
            header.setParallax(minY: header.frame.minY - cv.contentOffset.y, enabled: enabled)
        }
    }

    // MARK: Live heroes

    /// One timer for every hero: every `HeroClock.interval` it crossfades the (at most two) visible heroes nearest the
    /// center of the screen. Nothing moves while scrolling, scrubbing or pinching, with Reduce Motion, off Months, or
    /// when the app isn't active.
    private func startHeroTimer() {
        guard heroTask == nil else { return }
        heroTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: HeroClock.interval)
                guard !Task.isCancelled else { return }
                self?.advanceHeroes()
            }
        }
    }

    private func stopHeroTimer() {
        heroTask?.cancel()
        heroTask = nil
    }

    private func advanceHeroes() {
        guard isMonths(cur) else { return }
        if UIAccessibility.isReduceMotionEnabled {
            resetHeroes()
            return
        }
        guard !isBusy, !scrubberState.scrolling, !scrubberState.scrubbing, UIApplication.shared.applicationState == .active, view.window != nil else { return }
        let cv = current
        var heroes: [String: PinchHeroView] = [:]
        var candidates: [(id: String, picks: Int, midY: CGFloat)] = []
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) {
            guard let hero = cv.supplementaryView(forElementKind: MosaicLayout.heroKind, at: path) as? PinchHeroView, let id = hero.bucketID else { continue }
            heroes[id] = hero
            candidates.append((id, hero.picks.count, hero.frame.midY - cv.contentOffset.y))
        }
        for id in HeroClock.nearestCenter(candidates, viewportHeight: cv.bounds.height) {
            guard let hero = heroes[id] else { continue }
            hero.advance(pipeline: session.pipeline)
            heroShown[id] = hero.index
        }
    }

    /// Every hero back on its first pick (Reduce Motion).
    private func resetHeroes() {
        guard !heroShown.isEmpty else { return }
        heroShown = [:]
        if isMonths(cur), !isBusy { current.reloadData() }
    }

    // MARK: Month pill

    private func showPill(_ text: String) {
        pill.text = text
        guard pill.alpha < 1 || pill.layer.animationKeys() != nil else { return }
        pill.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.pill.alpha = 1 }
    }

    private func hidePill() {
        UIView.animate(withDuration: 0.3, delay: 0.4, options: [.beginFromCurrentState, .allowUserInteraction]) { self.pill.alpha = 0 }
    }

    // MARK: Settle (animates the progress to 0 or 1 after the fingers lift)

    private final class Settle {
        let link: CADisplayLink
        let start = CACurrentMediaTime()
        let from: CGFloat, to: CGFloat, duration: CFTimeInterval
        let done: () -> Void
        init(link: CADisplayLink, from: CGFloat, to: CGFloat, done: @escaping () -> Void) {
            self.link = link
            self.from = from
            self.to = to
            self.done = done
            duration = max(0.12, 0.25 * Double(abs(to - from)))
        }
    }

    private final class LinkTarget {
        weak var controller: PinchGridController?
        @objc func tick() { controller?.settleTick() }
    }

    private let linkTarget = LinkTarget()

    private func startSettle(to: CGFloat, done: @escaping () -> Void) {
        linkTarget.controller = self
        let link = CADisplayLink(target: linkTarget, selector: #selector(LinkTarget.tick))
        link.add(to: .main, forMode: .common)
        settle = Settle(link: link, from: t, to: to, done: done)
    }

    private func settleTick() {
        guard let s = settle else { return }
        let x = min(1, (CACurrentMediaTime() - s.start) / s.duration)
        let eased = 1 - pow(1 - x, 3)
        apply(progress: s.from + (s.to - s.from) * CGFloat(eased))
        if x >= 1 { endSettle(s) }
    }

    private func endSettle(_ s: Settle) {
        s.link.invalidate()
        settle = nil
        apply(progress: s.to)
        s.done()
    }

    private func finishSettleNow() {
        guard let s = settle else { return }
        endSettle(s)
    }

    // MARK: Reduce Motion

    /// No scaling: past a threshold the next level's grid crossfades in, anchored on the same photo.
    private func changedWithoutMotion(_ g: UIPinchGestureRecognizer) {
        let s = g.scale / base
        let zoomIn: Bool
        if s > 1.25 { zoomIn = true } else if s < 0.8 { zoomIn = false } else { return }
        base = g.scale
        guard beginStep(zoomIn: zoomIn), let st = step else { return }
        let to = st.to
        let a = views[st.from], b = views[to]
        a.transform = .identity
        b.transform = .identity
        a.alpha = 1
        b.alpha = 0
        isCrossfading = true
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseInOut]) {
            a.alpha = 0
            b.alpha = 1
        } completion: { [weak self] _ in
            guard let self else { return }
            a.isHidden = true
            a.alpha = 1
            view.bringSubviewToFront(b)
            step = nil
            cur = to
            isCrossfading = false
            Haptics.tap()
            if !isPinching { finishGesture() }
        }
    }
}

// MARK: - Data source and delegates

extension PinchGridController: UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        PinchLevels.order[collectionView.tag] == .years ? groupYears.count : sectionIDs.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if PinchLevels.order[collectionView.tag] == .years { return groupCounts.indices.contains(section) ? groupCounts[section] : 0 }
        if isMonths(collectionView.tag) { return mosaic.months.indices.contains(section) ? mosaic.months[section].items : 0 }
        return counts.indices.contains(section) ? counts[section] : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PinchCell.reuseID, for: indexPath) as! PinchCell
        if let a = asset(at: indexPath, in: collectionView) {
            cell.configure(a, pipeline: session.pipeline, maxPixel: maxPixel(forLevel: collectionView.tag))
        } else {
            cell.showPlaceholder()
            if let month = monthPath(indexPath, level: collectionView.tag) { want(sections: [month.section]) }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let section = indexPath.section
        if isMonths(collectionView.tag) {
            return kind == MosaicLayout.heroKind ? heroView(collectionView, at: indexPath) : mosaicHeader(collectionView, at: indexPath)
        }
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: PinchHeader.reuseID, for: indexPath) as! PinchHeader
        if PinchLevels.order[collectionView.tag] == .years {
            header.title = groupYears.indices.contains(section) ? String(groupYears[section]) : ""
        } else {
            header.title = sectionIDs.indices.contains(section) ? title(forSection: section) : ""
        }
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let a = asset(at: indexPath, in: collectionView) else { return }
        router.openViewer(a, in: store.loadedAssets, followsTimeline: true)
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let level = collectionView.tag
        want(sections: Set(indexPaths.compactMap { monthPath($0, level: level)?.section }))
        let px = maxPixel(forLevel: level)
        let pipeline = session.pipeline
        for path in indexPaths {
            let key = PrefetchKey(level: level, section: path.section, item: path.item)
            guard prefetchTasks[key] == nil, let a = asset(at: path, in: collectionView), pipeline.cached(a.id, .thumbnail, maxPixel: px) == nil else { continue }
            let id = a.id
            prefetchTasks[key] = Task { _ = try? await pipeline.image(id, .thumbnail, maxPixel: px) }
        }
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for path in indexPaths {
            prefetchTasks.removeValue(forKey: PrefetchKey(level: collectionView.tag, section: path.section, item: path.item))?.cancel()
        }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        prefetchTasks.removeValue(forKey: PrefetchKey(level: collectionView.tag, section: indexPath.section, item: indexPath.item))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === current, !isBusy else { return }
        if (scrollView.isDragging || scrollView.isDecelerating) && !scrubberState.scrolling { scrubberState.scrolling = true }
        updateTopMonth()
        if isMonths(scrollView.tag) { updateParallax() }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, scrollView === current { scrubberState.scrolling = false }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === current { scrubberState.scrolling = false }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// MARK: - SwiftUI host

/// Swaps in for `TimelineGrid` in All photos when the Developer toggle is on: the grid with the scrubber over it.
struct PinchGridPrototype: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Binding var levelRaw: Int
    var bottomInset: CGFloat
    /// A month word was tapped; the argument is the month at the top of the grid.
    var onOpenJumpList: (String?) -> Void = { _ in }
    @State private var scrubber = PinchScrubberState()
    @State private var scrubberVisible = false

    var body: some View {
        let buckets = session.timeline.buckets
        // Same rules as `TimelineGrid`: only while scrolling or scrubbing (fading 1.5 s later), always there for
        // VoiceOver, and hidden during a pinch.
        let shown = (scrubberVisible || voiceOver) && !scrubber.pinching
        PinchGridHost(levelRaw: $levelRaw, bottomInset: bottomInset, scrubber: scrubber, onOpenJumpList: onOpenJumpList)
            .overlay(alignment: .trailing) {
                if !buckets.isEmpty {
                    TimelineScrubber(buckets: buckets, currentBucketID: scrubber.currentBucketID,
                                     onScrub: { b, within in scrubber.onScrub(b, within) },
                                     onDragging: { scrubber.scrubbing = $0 },
                                     lensYearOnly: scrubber.yearLens)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .animation(Motion.fade, value: shown)
                        .padding(.top, 24)
                        .padding(.bottom, bottomInset + 30)
                }
            }
            .task(id: scrubber.scrolling || scrubber.scrubbing) {
                if scrubber.scrolling || scrubber.scrubbing { scrubberVisible = true; return }
                try? await Task.sleep(for: .milliseconds(1500))
                if !Task.isCancelled { scrubberVisible = false }
            }
    }
}

private struct PinchGridHost: UIViewControllerRepresentable {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Binding var levelRaw: Int
    var bottomInset: CGFloat
    let scrubber: PinchScrubberState
    let onOpenJumpList: (String?) -> Void

    func makeUIViewController(context: Context) -> PinchGridController {
        let vc = PinchGridController(session: session, router: router, scrubber: scrubber)
        vc.initialLevel = ZoomLevel(rawValue: levelRaw) ?? .months
        vc.bottomInset = bottomInset
        vc.onLevelChange = { level in context.coordinator.set(level) }
        vc.onOpenJumpList = onOpenJumpList
        return vc
    }

    func updateUIViewController(_ vc: PinchGridController, context: Context) {
        context.coordinator.binding = $levelRaw
        vc.bottomInset = bottomInset
        vc.onOpenJumpList = onOpenJumpList
        // Reading these makes SwiftUI call this method again when the store or a month request changes.
        _ = session.timeline.revision
        _ = session.timeline.buckets.count
        _ = router.allPhotosMonth
        vc.update(session: session, router: router)
    }

    func makeCoordinator() -> Coordinator { Coordinator(binding: $levelRaw) }

    @MainActor final class Coordinator {
        var binding: Binding<Int>
        init(binding: Binding<Int>) { self.binding = binding }
        func set(_ level: ZoomLevel) { if binding.wrappedValue != level.rawValue { binding.wrappedValue = level.rawValue } }
    }
}
#endif

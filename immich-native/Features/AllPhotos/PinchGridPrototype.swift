#if DEBUG
import SwiftUI
import UIKit

// A debug-only prototype: the All photos grid in a `UICollectionView`, with a live, continuous pinch.
//
// The question it answers: does `startInteractiveTransition(to:)` driven by a pinch feel like Apple Photos
// (every photo travels to its place in the new grid while the fingers move, the photo under the fingers stays
// under them, and one pinch flows through every column count without lifting)?
//
// Rules the code keeps:
// - One section per month bucket, the same sections and items in every layout (transition layouts need that).
// - Flow layouts with a fixed square `itemSize`; no per-item size callbacks, so 100k items lay out fast.
// - Nothing O(library) per pinch or scroll frame: the gesture sets one progress and one content offset.
// - Sections are never reloaded during a transition; store changes wait until it ends.

// MARK: - Steps

/// The column counts one pinch passes through, most zoomed in first. Tune here.
enum PinchSteps {
    static let phone = [3, 4, 5, 7, 10, 14]
    static let pad = [6, 8, 12, 18, 24]

    static func columns(regular: Bool) -> [Int] { regular ? pad : phone }

    /// Tile gap for a column count (matches `ZoomLevel.spacing` at the three real levels).
    static func spacing(columns: Int) -> CGFloat {
        switch columns {
        case ..<4: 4
        case ..<10: 3
        default: 1.5
        }
    }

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

    /// The stored level a column count is closest to (day-ish at 3, month at 4–7, year at 10+).
    static func level(forColumns columns: Int, regular: Bool) -> ZoomLevel {
        let days = ZoomLevel.days.columns(regular: regular)
        let months = ZoomLevel.months.columns(regular: regular)
        if columns <= days { return .days }
        if columns <= months + (regular ? 4 : 3) { return .months }
        return .years
    }
}

// MARK: - Layout

/// State shared by every layout: the content offset the next layout change should land on, so a finished or
/// cancelled transition keeps the anchored photo under the fingers.
@MainActor final class PinchAnchorState {
    var offset: CGPoint?
}

/// A flow layout with fixed square items. It lands on the shared anchor offset when a transition ends.
final class PinchFlowLayout: UICollectionViewFlowLayout {
    let columns: Int
    private let anchor: PinchAnchorState

    init(columns: Int, width: CGFloat, scale: CGFloat, anchor: PinchAnchorState) {
        self.columns = columns
        self.anchor = anchor
        super.init()
        let gap = PinchSteps.spacing(columns: columns)
        let side = (((width - gap * CGFloat(columns - 1)) / CGFloat(columns)) * scale).rounded(.down) / scale
        scrollDirection = .vertical
        itemSize = CGSize(width: side, height: side)
        minimumInteritemSpacing = gap
        minimumLineSpacing = gap
        headerReferenceSize = CGSize(width: width, height: PinchSteps.headerHeight(columns: columns))
        sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
        sectionHeadersPinToVisibleBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func targetContentOffset(forProposedContentOffset proposed: CGPoint) -> CGPoint {
        MainActor.assumeIsolated { anchor.offset ?? proposed }
    }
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

// MARK: - Controller

@MainActor final class PinchGridController: UIViewController {
    private var session: Session
    private var router: Router
    var onLevelChange: (ZoomLevel) -> Void = { _ in }
    var initialLevel = ZoomLevel.months
    var bottomInset: CGFloat = 130 { didSet { collectionView?.contentInset.bottom = bottomInset } }

    private var store: TimelineStore { session.timeline }

    // Data snapshot: fixed while a transition runs.
    private var sectionIDs: [String] = []
    private var counts: [Int] = []
    private var versions: [Int] = []
    private var storeIsDirty = false

    private var collectionView: UICollectionView!
    private let anchorState = PinchAnchorState()
    private var columnSteps: [Int] = PinchSteps.phone
    private var layouts: [Int: PinchFlowLayout] = [:]
    private var layoutWidth: CGFloat = 0
    /// The settled step (index into `columnSteps`).
    private var step = 0
    private var isRegular = false
    private var didSetUp = false

    // Pinch state.
    private var pinch: UIPinchGestureRecognizer!
    private var base: CGFloat = 1
    private var anchorPath: IndexPath?
    private var grab = CGPoint(x: 0.5, y: 0.5)
    private var viewportPoint = CGPoint.zero
    private var active: (layout: UICollectionViewTransitionLayout, target: Int)?
    private var progress: CGFloat = 0
    private var retryScheduled = false
    private var settle: Settle?
    private var isPinching = false

    // Loading.
    private var wanted = Set<Int>()
    private var loadTask: Task<Void, Never>?
    private var prefetchTasks: [IndexPath: Task<Void, Never>] = [:]
    private var titles: [String: String] = [:]
    private let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return f
    }()

    init(session: Session, router: Router) {
        self.session = session
        self.router = router
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewFlowLayout())
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = .clear
        cv.contentInsetAdjustmentBehavior = .never
        cv.contentInset.bottom = bottomInset
        cv.verticalScrollIndicatorInsets.bottom = bottomInset
        cv.alwaysBounceVertical = true
        cv.register(PinchCell.self, forCellWithReuseIdentifier: PinchCell.reuseID)
        cv.register(PinchHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PinchHeader.reuseID)
        cv.dataSource = self
        cv.delegate = self
        cv.prefetchDataSource = self
        cv.isPrefetchingEnabled = true
        view.addSubview(cv)
        collectionView = cv

        pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        cv.addGestureRecognizer(pinch)
        applySnapshot(reload: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        guard width > 0, active == nil, settle == nil, !isPinching else { return }
        let regular = traitCollection.horizontalSizeClass == .regular
        if !didSetUp {
            didSetUp = true
            isRegular = regular
            columnSteps = PinchSteps.columns(regular: regular)
            let want = initialLevel.columns(regular: regular)
            step = columnSteps.firstIndex(of: want) ?? 0
            installLayout(width: width)
        } else if abs(width - layoutWidth) > 0.5 || regular != isRegular {
            // Rotation or a split-view resize: rebuild the layouts for the new width.
            isRegular = regular
            let cols = columnSteps[step]
            columnSteps = PinchSteps.columns(regular: regular)
            step = columnSteps.enumerated().min { abs($0.element - cols) < abs($1.element - cols) }?.offset ?? 0
            installLayout(width: width)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { [weak self] in
            guard let self else { return }
            if !store.listLoaded { await store.loadList() }
            if let first = store.buckets.first { store.ensureLoaded(first) }
        }
    }

    private func installLayout(width: CGFloat) {
        layoutWidth = width
        layouts.removeAll()
        collectionView.setCollectionViewLayout(layout(for: step), animated: false)
    }

    private func layout(for index: Int) -> PinchFlowLayout {
        if let hit = layouts[index] { return hit }
        let made = PinchFlowLayout(columns: columnSteps[index], width: layoutWidth, scale: view.window?.screen.scale ?? traitCollection.displayScale,
                                   anchor: anchorState)
        layouts[index] = made
        return made
    }

    // MARK: Store

    func update(session: Session, router: Router) {
        self.session = session
        self.router = router
        storeChanged()
    }

    /// Called whenever `TimelineStore.revision` changes. Reloads only the sections that changed, and never during a transition.
    func storeChanged() {
        guard isViewLoaded else { return }
        if active != nil || settle != nil || isPinching {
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
        if sameShape {
            for i in newIDs.indices where newVersions[i] != versions[i] || newCounts[i] != counts[i] { changed.insert(i) }
        }
        sectionIDs = newIDs
        counts = newCounts
        versions = newVersions
        guard reload, collectionView != nil else { return }
        if !sameShape {
            collectionView.reloadData()
        } else if !changed.isEmpty {
            UIView.performWithoutAnimation { collectionView.reloadSections(changed) }
        }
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

    private var maxPixel: Int? { PinchSteps.level(forColumns: columnSteps[step], regular: isRegular).thumbnailMaxPixel }

    private func title(forSection section: Int) -> String {
        let id = sectionIDs[section]
        if let hit = titles[id] { return hit }
        guard let bucket = store.bucket(id) else { return "" }
        let text = monthFormatter.string(from: bucket.date)
        titles[id] = text
        return text
    }

    private func asset(at path: IndexPath) -> Asset? {
        guard sectionIDs.indices.contains(path.section), let bucket = store.bucket(sectionIDs[path.section]),
              let assets = bucket.assets, assets.indices.contains(path.item) else { return nil }
        return assets[path.item]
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

    private func currentViewportPoint(_ g: UIPinchGestureRecognizer) -> CGPoint {
        let p = g.location(in: view)
        return CGPoint(x: p.x - collectionView.frame.minX, y: p.y - collectionView.frame.minY)
    }

    private func began(_ g: UIPinchGestureRecognizer) {
        finishSettleNow()
        isPinching = true
        // Stop any scroll deceleration and keep the scroll pan from fighting the pinch.
        collectionView.setContentOffset(collectionView.contentOffset, animated: false)
        collectionView.panGestureRecognizer.isEnabled = false
        base = g.scale
        viewportPoint = currentViewportPoint(g)
        anchorState.offset = nil
        chooseAnchor(at: viewportPoint)
    }

    /// The photo under the fingers (or the nearest visible one), and where in the photo the fingers are.
    private func chooseAnchor(at viewport: CGPoint) {
        let content = CGPoint(x: viewport.x + collectionView.contentOffset.x, y: viewport.y + collectionView.contentOffset.y)
        var path = collectionView.indexPathForItem(at: content)
        if path == nil {
            var best = CGFloat.greatestFiniteMagnitude
            for p in collectionView.indexPathsForVisibleItems {
                guard let f = collectionView.layoutAttributesForItem(at: p)?.frame else { continue }
                let d = hypot(f.midX - content.x, f.midY - content.y)
                if d < best { best = d; path = p }
            }
        }
        anchorPath = path
        if let path, let f = collectionView.layoutAttributesForItem(at: path)?.frame, f.width > 0 {
            grab = CGPoint(x: min(1.5, max(-0.5, (content.x - f.minX) / f.width)), y: min(1.5, max(-0.5, (content.y - f.minY) / f.height)))
        }
    }

    private func changed(_ g: UIPinchGestureRecognizer) {
        guard isPinching else { return }
        viewportPoint = currentViewportPoint(g)
        if UIAccessibility.isReduceMotionEnabled { changedWithoutMotion(g); return }
        drive(scale: g.scale)
    }

    /// Re-runs the update for the current scale (used to resume after a deferred start).
    private func drive(scale: CGFloat) {
        var hops = 0
        while hops <= columnSteps.count {
            hops += 1
            let s = scale / base
            let target = s >= 1 ? step - 1 : step + 1
            guard columnSteps.indices.contains(target) else {
                // At the end of the range: stop any transition and rebase, so reversing responds at once.
                if active != nil { cancelActive() }
                base = scale
                return
            }
            if let a = active, a.target != target { cancelActive() }
            if active == nil, !beginTransition(to: target) {
                scheduleRetry()
                return
            }
            guard let a = active else { return }
            let r = CGFloat(columnSteps[step]) / CGFloat(columnSteps[target])
            let raw = r > 1 ? (s - 1) / (r - 1) : (1 - s) / (1 - r)
            let p = min(1, max(0, raw))
            setProgress(p, on: a.layout)
            if p < 1 { return }
            // Hand over: the transition layout already matches the target, so finishing doesn't move anything.
            completeActive()
            base *= r
        }
    }

    private func scheduleRetry() {
        guard !retryScheduled else { return }
        retryScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            retryScheduled = false
            if isPinching, pinch.state == .changed { drive(scale: pinch.scale) }
        }
    }

    private func beginTransition(to target: Int) -> Bool {
        // A previous finish may still be tearing down its transition layout.
        guard !(collectionView.collectionViewLayout is UICollectionViewTransitionLayout) else { return false }
        guard anchorPath != nil else { return false }
        let next = layout(for: target)
        let tl = collectionView.startInteractiveTransition(to: next) { _, _ in }
        active = (tl, target)
        progress = 0
        return true
    }

    private func setProgress(_ p: CGFloat, on tl: UICollectionViewTransitionLayout) {
        progress = p
        tl.transitionProgress = p
        tl.invalidateLayout()
        applyAnchorOffset(using: { tl.layoutAttributesForItem(at: $0)?.frame }, contentHeight: tl.collectionViewContentSize.height)
    }

    /// Moves the content so the grabbed point of the anchor photo sits under the fingers.
    private func applyAnchorOffset(using frameFor: (IndexPath) -> CGRect?, contentHeight: CGFloat) {
        guard let path = anchorPath, let f = frameFor(path) else { return }
        let cv = collectionView!
        let wantY = f.minY + grab.y * f.height - viewportPoint.y
        let minY = -cv.contentInset.top
        let maxY = max(minY, contentHeight - cv.bounds.height + cv.contentInset.bottom)
        let y = min(max(wantY, minY), maxY)
        anchorState.offset = CGPoint(x: 0, y: y)
        if cv.contentOffset.y != y { cv.contentOffset = CGPoint(x: 0, y: y) }
    }

    /// Finishes the active transition at progress 1 and makes its target the settled step.
    private func completeActive() {
        guard let a = active else { return }
        let from = columnSteps[step]
        collectionView.finishInteractiveTransition()
        active = nil
        step = a.target
        progress = 0
        layoutDidSettle(changedFrom: from)
    }

    /// Cancels the active transition (back to the settled layout).
    private func cancelActive() {
        guard let a = active else { return }
        setProgress(0, on: a.layout)
        collectionView.cancelInteractiveTransition()
        active = nil
        progress = 0
    }

    private func ended(_ g: UIPinchGestureRecognizer) {
        guard isPinching else { return }
        isPinching = false
        collectionView.panGestureRecognizer.isEnabled = true
        guard let a = active else {
            gestureDidEnd()
            return
        }
        let sameWay = (a.target < step) == (g.velocity > 0)
        let finish = progress > 0.5 || (sameWay && abs(g.velocity) > 1 && progress > 0.1)
        startSettle(from: progress, to: finish ? 1 : 0, layout: a.layout, target: a.target)
    }

    private func gestureDidEnd() {
        anchorPath = nil
        anchorState.offset = nil
        onLevelChange(PinchSteps.level(forColumns: columnSteps[step], regular: isRegular))
        if storeIsDirty { applySnapshot(reload: true) }
    }

    /// Visible cells decode at the size of the step the grid settled on.
    private func layoutDidSettle(changedFrom: Int) {
        guard columnSteps[step] != changedFrom else { return }
        Haptics.tap()
        let px = maxPixel
        for case let cell as PinchCell in collectionView.visibleCells {
            guard let path = collectionView.indexPath(for: cell), let a = asset(at: path) else { continue }
            cell.configure(a, pipeline: session.pipeline, maxPixel: px)
        }
    }

    // MARK: Settle (animates the progress to 0 or 1 after the fingers lift)

    private final class Settle {
        let link: CADisplayLink
        let start = CACurrentMediaTime()
        let from: CGFloat, to: CGFloat, duration: CFTimeInterval
        let layout: UICollectionViewTransitionLayout
        let target: Int
        init(link: CADisplayLink, from: CGFloat, to: CGFloat, layout: UICollectionViewTransitionLayout, target: Int) {
            self.link = link
            self.from = from
            self.to = to
            self.layout = layout
            self.target = target
            duration = max(0.12, 0.3 * Double(abs(to - from)))
        }
    }

    private final class LinkTarget {
        weak var controller: PinchGridController?
        @objc func tick() { controller?.settleTick() }
    }

    private let linkTarget = LinkTarget()

    private func startSettle(from: CGFloat, to: CGFloat, layout: UICollectionViewTransitionLayout, target: Int) {
        linkTarget.controller = self
        let link = CADisplayLink(target: linkTarget, selector: #selector(LinkTarget.tick))
        link.add(to: .main, forMode: .common)
        settle = Settle(link: link, from: from, to: to, layout: layout, target: target)
    }

    private func settleTick() {
        guard let s = settle else { return }
        let t = min(1, (CACurrentMediaTime() - s.start) / s.duration)
        let eased = 1 - pow(1 - t, 3)
        let p = s.from + (s.to - s.from) * CGFloat(eased)
        setProgress(p, on: s.layout)
        if t >= 1 { endSettle(s) }
    }

    private func endSettle(_ s: Settle) {
        s.link.invalidate()
        settle = nil
        if s.to >= 1 { completeActive() } else { cancelActive() }
        gestureDidEnd()
    }

    private func finishSettleNow() {
        guard let s = settle else { return }
        setProgress(s.to, on: s.layout)
        endSettle(s)
    }

    // MARK: Reduce Motion

    /// No interactive transition: swap layouts without animation when the pinch passes a threshold.
    private func changedWithoutMotion(_ g: UIPinchGestureRecognizer) {
        let s = g.scale / base
        let target: Int
        if s > 1.25 { target = step - 1 } else if s < 0.8 { target = step + 1 } else { return }
        base = g.scale
        guard columnSteps.indices.contains(target) else { return }
        let from = columnSteps[step]
        step = target
        collectionView.setCollectionViewLayout(layout(for: target), animated: false)
        collectionView.layoutIfNeeded()
        let next = layout(for: target)
        applyAnchorOffset(using: { next.layoutAttributesForItem(at: $0)?.frame }, contentHeight: next.collectionViewContentSize.height)
        layoutDidSettle(changedFrom: from)
    }
}

// MARK: - Data source and delegates

extension PinchGridController: UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    func numberOfSections(in collectionView: UICollectionView) -> Int { sectionIDs.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        counts.indices.contains(section) ? counts[section] : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PinchCell.reuseID, for: indexPath) as! PinchCell
        if let a = asset(at: indexPath) {
            cell.configure(a, pipeline: session.pipeline, maxPixel: maxPixel)
        } else {
            cell.showPlaceholder()
            want(sections: [indexPath.section])
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: PinchHeader.reuseID, for: indexPath) as! PinchHeader
        header.title = sectionIDs.indices.contains(indexPath.section) ? title(forSection: indexPath.section) : ""
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let a = asset(at: indexPath) else { return }
        router.openViewer(a, in: store.loadedAssets, followsTimeline: true)
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        want(sections: Set(indexPaths.map(\.section)))
        let px = maxPixel
        let pipeline = session.pipeline
        for path in indexPaths {
            guard prefetchTasks[path] == nil, let a = asset(at: path), pipeline.cached(a.id, .thumbnail, maxPixel: px) == nil else { continue }
            let id = a.id
            prefetchTasks[path] = Task { _ = try? await pipeline.image(id, .thumbnail, maxPixel: px) }
        }
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for path in indexPaths {
            prefetchTasks.removeValue(forKey: path)?.cancel()
        }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        prefetchTasks.removeValue(forKey: indexPath)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// MARK: - SwiftUI host

/// Swaps in for `TimelineGrid` in All photos when the Developer toggle is on.
struct PinchGridPrototype: UIViewControllerRepresentable {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Binding var levelRaw: Int
    var bottomInset: CGFloat

    func makeUIViewController(context: Context) -> PinchGridController {
        let vc = PinchGridController(session: session, router: router)
        vc.initialLevel = ZoomLevel(rawValue: levelRaw) ?? .months
        vc.bottomInset = bottomInset
        vc.onLevelChange = { level in context.coordinator.set(level) }
        return vc
    }

    func updateUIViewController(_ vc: PinchGridController, context: Context) {
        context.coordinator.binding = $levelRaw
        vc.bottomInset = bottomInset
        // Reading these makes SwiftUI call this method again when the store changes.
        _ = session.timeline.revision
        _ = session.timeline.buckets.count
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

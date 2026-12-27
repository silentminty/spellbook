import SwiftUI
import UIKit

// The All photos grid in `UICollectionView`s, with a "glass depth" pinch. While the fingers move, the current
// level scales under them and fades out, and the next level (already laid out and anchored on the same photo)
// fades in behind it. Tiles never travel between positions. One pinch goes Days -> Months -> Years, and back;
// past either end it stops. (The levels are Days, Months, Months at 5 across, and Years.)
//
// Rules the code keeps:
// - One collection view per level, each with its own fixed flow layout. No layout transitions anywhere.
// - During a pinch a view only gets a `transform` and an `alpha`; `contentOffset` is set once when a neighbor
//   is prepared and once when a pane takes over, so a frame costs O(1), never O(library).
// - Sections are never reloaded during a pinch; store changes wait until it ends.

// MARK: - Controller

@MainActor final class LibraryGridController: UIViewController {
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
    private let pill = LibraryMonthPill()
    private var storeIsDirty = false

    // The mosaic levels (Months, and Months at 5 across). A month's hero takes one photo out of the cell flow; `infos` says which.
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
    /// Per-level state of a mosaic level: its shapes (shared with its layout), the month infos and a cache of them
    /// by bucket id (an info depends on the column count, so each level keeps its own).
    private final class MosaicState {
        let model = MosaicModel()
        var infos: [MosaicInfo] = []
        var cache: [String: MosaicInfo] = [:]
    }
    /// Indexed like `views`; only the mosaic levels' entries are used.
    private let mosaics: [MosaicState] = LibraryLevels.order.map { _ in MosaicState() }
    private func infos(_ level: Int) -> [MosaicInfo] { mosaics[level].infos }
    /// Days: each month's photos per day (shared with the Days layout), and a cache of the day counts by bucket id.
    private let daysModel = DaysModel()
    private var dayCache: [String: (version: Int, days: [Int])] = [:]
    /// Which pick each hero shows, by bucket id (absent: the first).
    private var heroShown: [String: Int] = [:]
    private var heroTask: Task<Void, Never>?
    var onOpenJumpList: (String?) -> Void = { _ in }

    /// One collection view per level (`LibraryLevels.order`). Only `current` is visible at rest.
    private var views: [UICollectionView] = []
    private var layouts: [UICollectionViewLayout] = []
    /// Tile side per level (the layouts differ in type, so the pinch reads sizes from here).
    private var tileSides: [CGFloat] = []
    /// Neighbors whose data changed while hidden; they reload before they show.
    private var stale = [Bool](repeating: false, count: LibraryLevels.order.count)
    private var layoutWidth: CGFloat = 0
    /// How Years tiles are drawn at the current width (set with the layouts).
    private var yearTile = LibraryYearTile(pixelSide: 0, scale: 1, radius: 0)
    private var isRegular = false
    private var didSetUp = false
    /// The settled level (index into `LibraryLevels.order`).
    private var cur = 1 {
        didSet {
            scrubberState.yearLens = LibraryLevels.order[cur] == .years
            scrubNeedsLayout = true
        }
    }
    /// Scrubbing forces a layout only when something changed since the last jump, so several jumps in one frame cost one layout.
    private var scrubNeedsLayout = true
    private var current: UICollectionView { views[cur] }
    private let scrubberState: LibraryGridState
    private let selection: SelectionModel
    /// Select mode and selection as the visible cells last drew them, so a change redraws only what differs.
    private var selectingShown = false
    private var idsShown = Set<String>()
    /// Bumped on every selection change; a level whose cells were drawn at an older stamp refreshes before it shows.
    private var selectionStamp = 0
    private var selectionApplied = [Int](repeating: 0, count: LibraryLevels.order.count)
    private var paintPans: [UIPanGestureRecognizer] = []
    /// A long press just started select mode: the tap that ends it must not open or toggle anything.
    private var suppressTaps = false
    private var hoveredAsset: Asset?
    private weak var hoverTarget: UIView?
    private var lastTopRequest: UInt
    private var lastJumpRequest: UInt
    /// False while another All photos is the one on screen (a visited section stays alive under the others):
    /// then the router's requests are left for that one.
    var isActive = true
    private var pendingTop = false
    private var lastStoreStamp: StoreStamp?
    private struct DayLanding: Equatable {
        let day: Date
        var asset: AllPhotosAssetTarget?
    }

    private var dayLoad: (landing: DayLanding, task: Task<Void, Never>)?
    private var hasAppeared = false

    private struct StoreStamp: Equatable {
        let store: ObjectIdentifier
        let revision: Int
        let count: Int
    }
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

    init(session: Session, router: Router, scrubber: LibraryGridState, selection: SelectionModel) {
        self.session = session
        self.router = router
        self.scrubberState = scrubber
        self.selection = selection
        selectingShown = selection.isSelecting
        idsShown = selection.ids
        lastTopRequest = router.allPhotosTopRequest
        lastJumpRequest = router.allPhotosJumpRequest
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        cur = LibraryLevels.order.firstIndex(of: initialLevel) ?? 1
        for index in LibraryLevels.order.indices {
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
            if isYears(index) {
                cv.register(LibraryYearCell.self, forCellWithReuseIdentifier: LibraryYearCell.reuseID)
            } else {
                cv.register(LibraryCell.self, forCellWithReuseIdentifier: LibraryCell.reuseID)
            }
            // The mosaic levels and Years share the huge thin word header; the mosaic levels also have heroes.
            if isMosaic(index) || isYears(index) {
                cv.register(
                    MosaicMonthHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                    withReuseIdentifier: MosaicMonthHeader.reuseID)
            }
            if isMosaic(index) {
                cv.register(
                    MosaicHeroView.self, forSupplementaryViewOfKind: MosaicLayout.heroKind,
                    withReuseIdentifier: MosaicHeroView.reuseID)
            } else if !isYears(index) {
                cv.register(
                    LibraryHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                    withReuseIdentifier: LibraryHeader.reuseID)
            }
            if isDays(index) {
                cv.register(
                    LibraryDayHeader.self, forSupplementaryViewOfKind: DaysLayout.dayKind,
                    withReuseIdentifier: LibraryDayHeader.reuseID)
            }
            cv.delegate = self
            cv.prefetchDataSource = self
            cv.isPrefetchingEnabled = true
            // Select mode: a horizontal drag paints; vertical drags still scroll (the scroll pan waits for this one while selecting).
            let paint = UIPanGestureRecognizer(target: self, action: #selector(painted(_:)))
            paint.maximumNumberOfTouches = 1
            paint.delegate = self
            paint.isEnabled = false
            cv.addGestureRecognizer(paint)
            paintPans.append(paint)
            let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            // The system's usual hold (0.5 s), so a finger that rests while scrolling or reading doesn't start select mode.
            long.minimumPressDuration = 0.5
            long.delegate = self
            cv.addGestureRecognizer(long)
            cv.addInteraction(UIPointerInteraction(delegate: self))
            cv.isHidden = index != cur
            views.append(cv)
            view.addSubview(cv)
        }
        scrubberState.onScrub = { [weak self] bucket, fraction in self?.scrub(to: bucket, fraction: fraction) }
        scrubberState.onScrubbingChange = { [weak self] scrubbing in if !scrubbing { self?.scrubEnded() } }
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

        // Hardware keyboard (iPad): Space previews the hovered, selected or topmost photo; ⌘A selects the section at the top.
        let space = UIKeyCommand(title: "Preview", action: #selector(quickLook), input: " ")
        space.wantsPriorityOverSystemBehavior = true
        addKeyCommand(space)
        addKeyCommand(
            UIKeyCommand(
                title: "Select all in section", action: #selector(selectTopSection), input: "a", modifierFlags: .command
            ))
        // Esc leaves select mode. AllPhotosView's own Esc handler doesn't see the key while this controller has focus.
        let escape = UIKeyCommand(title: "Done", action: #selector(endSelecting), input: UIKeyCommand.inputEscape)
        escape.wantsPriorityOverSystemBehavior = true
        addKeyCommand(escape)
        updateGestureEnabling()
    }

    override var canBecomeFirstResponder: Bool { true }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        // Only claim Esc while selecting, so it still reaches the rest of the screen otherwise.
        if action == #selector(endSelecting) { return selection.isSelecting }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc private func endSelecting() {
        guard selection.isSelecting else { return }
        selection.done()
        selectionChanged()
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
            honorDateRequest()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hasAppeared = false
        stopHeroTimer()
        resignFirstResponder()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        if router.allPhotosAsset != nil {
            DispatchQueue.main.async { [weak self] in self?.honorDateRequest() }
        }
        becomeFirstResponder()
        startHeroTimer()
        Task { [weak self] in
            guard let self else { return }
            if !store.listLoaded { await store.loadList() }
            if let first = store.shownBuckets.first { store.ensureLoaded(first) }
        }
    }

    private func installLayouts(width: CGFloat) {
        layoutWidth = width
        scrubNeedsLayout = true
        let scale = view.window?.screen.scale ?? traitCollection.displayScale
        tileSides = LibraryLevels.order.map {
            LibraryFlowLayout.tileSide(level: $0, regular: isRegular, width: width, scale: scale)
        }
        if let years = LibraryLevels.order.firstIndex(of: .years) {
            yearTile = LibraryYearTile(
                pixelSide: Int((tileSides[years] * scale).rounded()), scale: scale, radius: ZoomLevel.years.tileRadius)
        }
        rebuildMosaic()
        rebuildDays()
        layouts = LibraryLevels.order.enumerated().map { index, level in
            if level == .days {
                let columns = level.columns(regular: isRegular)
                return DaysLayout(
                    model: daysModel,
                    geometry: DaysGeometry(
                        columns: columns, tile: tileSides[index], gap: level.spacing,
                        monthHeader: LibraryLevels.headerHeight(columns: columns)))
            }
            if level.isMosaic {
                let columns = level.columns(regular: isRegular)
                return MosaicLayout(
                    model: mosaics[index].model,
                    geometry: MosaicGeometry(columns: columns, tile: tileSides[index], gap: level.spacing))
            }
            return LibraryFlowLayout(level: level, regular: isRegular, width: width, scale: scale)
        }
        for (index, cv) in views.enumerated() {
            cv.setCollectionViewLayout(layouts[index], animated: false)
        }
    }

    // MARK: Store

    func update(session: Session, router: Router) {
        self.session = session
        self.router = router
        refreshSnapshotIfNeeded()
        selectionChanged()
        guard isActive else {
            // Requests made while another grid is on screen are that grid's, not ones to replay later.
            lastTopRequest = router.allPhotosTopRequest
            lastJumpRequest = router.allPhotosJumpRequest
            return
        }
        // Not inside the SwiftUI update that called this: the requests are cleared once they are honored.
        if router.allPhotosTopRequest != lastTopRequest {
            DispatchQueue.main.async { [weak self] in self?.handleTopRequest() }
        }
        if router.allPhotosMonth != nil || router.allPhotosDay != nil || router.allPhotosAsset != nil || dayLoad != nil
        {
            DispatchQueue.main.async { [weak self] in self?.honorDateRequest() }
        }
        if router.allPhotosJumpRequest != lastJumpRequest {
            DispatchQueue.main.async { [weak self] in self?.handleJumpRequest() }
        }
    }

    /// SwiftUI also calls update for selection and navigation. Re-diff only when the timeline changes.
    private func refreshSnapshotIfNeeded() {
        let stamp = StoreStamp(
            store: ObjectIdentifier(store), revision: store.revision, count: store.shownBuckets.count)
        guard stamp != lastStoreStamp else { return }
        lastStoreStamp = stamp
        storeChanged()
    }

    /// Called whenever `TimelineStore.revision` changes. Reloads only the sections that changed, and never during a pinch.
    private func storeChanged() {
        guard isViewLoaded else { return }
        if isBusy {
            storeIsDirty = true
            return
        }
        applySnapshot(reload: true)
    }

    private func applySnapshot(reload: Bool) {
        storeIsDirty = false
        scrubNeedsLayout = true
        let buckets = store.shownBuckets
        let newIDs = buckets.map(\.id)
        let newCounts = buckets.map(\.shownCount)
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
        let oldShapes = mosaics.map { $0.model.months }
        let oldDays = daysModel.months
        sectionIDs = newIDs
        counts = newCounts
        versions = newVersions
        buildYearGroups(years: buckets.map(\.year))
        rebuildMosaic()
        rebuildDays()
        guard reload, !views.isEmpty else { return }
        for index in views.indices where index != cur && views[index].dataSource != nil { stale[index] = true }
        if sameShape && isDays(cur) && daysModel.months != oldDays {
            // A month that loads on Days gains its day headers and grows: keep the photo in view where it was.
            reloadKeepingPlace(current)
        } else if !sameShape || (isMosaic(cur) && mosaics[cur].model.months != oldShapes[cur]) {
            // Months re-lays out arithmetically in O(months); a month that loads can change its hero and cell count.
            UIView.performWithoutAnimation { current.reloadData() }
        } else if !changed.isEmpty {
            if countChanged && !isMosaic(cur) {
                let sections = LibraryLevels.order[cur] == .years ? IndexSet(changed.map { yearOfMonth[$0] }) : changed
                UIView.performWithoutAnimation { current.reloadSections(sections) }
            } else {
                // Same sizes: refill only the visible cells of the months that changed, so a month that finishes
                // loading while scrubbing doesn't rebuild every visible cell of its year.
                refreshVisible(months: changed)
            }
        }
        updateTopMonth(force: true)
    }

    /// Reconfigures the visible cells (and on Months the visible heroes) that show photos of `months`.
    private func refreshVisible(months: IndexSet) {
        let cv = current
        let level = cur
        let paths = cv.indexPathsForVisibleItems.filter {
            monthPath($0, level: level).map { months.contains($0.section) } ?? false
        }
        if !paths.isEmpty { UIView.performWithoutAnimation { cv.reconfigureItems(at: paths) } }
        guard isMosaic(level) else { return }
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind)
        where months.contains(path.section) {
            guard let hero = cv.supplementaryView(forElementKind: MosaicLayout.heroKind, at: path) as? MosaicHeroView
            else { continue }
            configureHero(hero, section: path.section, level: level)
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

    /// Rebuilds the per-month shapes of every mosaic level. A month's picks are computed once per bucket version and column count.
    private func rebuildMosaic() {
        for (level, zoom) in LibraryLevels.order.enumerated() where zoom.isMosaic {
            let state = mosaics[level]
            let columns = zoom.columns(regular: isRegular)
            let beside = MosaicGeometry.heroBesideCount(columns: columns)
            var live = Set<String>()
            var out: [MosaicInfo] = []
            out.reserveCapacity(sectionIDs.count)
            for (s, id) in sectionIDs.enumerated() {
                live.insert(id)
                if let hit = state.cache[id], hit.version == versions[s], hit.columns == columns {
                    out.append(hit)
                    continue
                }
                let info = makeMosaicInfo(id, version: versions[s], count: counts[s], columns: columns, beside: beside)
                state.cache[id] = info
                out.append(info)
            }
            if state.cache.count > live.count { state.cache = state.cache.filter { live.contains($0.key) } }
            state.infos = out
            state.model.set(
                zip(out, counts).map { info, count in
                    MosaicMonthShape(
                        items: info.hero ? max(0, count - 1) : count, hero: info.hero, leading: info.leading)
                })
        }
    }

    private func makeMosaicInfo(_ id: String, version: Int, count: Int, columns: Int, beside: Int) -> MosaicInfo {
        let month = store.bucket(id).map { LocalClock.monthKey($0.date) % 100 } ?? 1
        guard columns > MosaicGeometry.heroSpan else {
            return MosaicInfo(version: version, columns: columns, hero: false, heroIndex: -1, leading: true, picks: [])
        }
        guard let assets = store.bucket(id)?.shown else {
            // Not loaded: reserve the hero's space, as the SwiftUI grid's placeholders do.
            return MosaicInfo(
                version: version, columns: columns, hero: count > 0, heroIndex: 0,
                leading: MosaicHero.heroLeading(month: month), picks: [])
        }
        // The month's highlights are uploaded photos, unless it has none yet.
        let uploaded = assets.contains(where: \.isOnlyOnPhone) ? assets.filter { !$0.isOnlyOnPhone } : assets
        let picks = MosaicHero.picks(uploaded.isEmpty ? assets : uploaded)
        guard let first = picks.first, let at = assets.firstIndex(where: { $0.id == first.id }) else {
            return MosaicInfo(version: version, columns: columns, hero: false, heroIndex: -1, leading: true, picks: [])
        }
        return MosaicInfo(
            version: version, columns: columns, hero: true, heroIndex: at,
            leading: MosaicHero.heroLeading(month: month, besideFilled: assets.count - 1 >= beside), picks: picks)
    }

    /// Rebuilds the Days shapes: per loaded month, its photos per day. A month's days are computed once per bucket version.
    private func rebuildDays() {
        var live = Set<String>()
        var out: [DaysMonthShape] = []
        out.reserveCapacity(sectionIDs.count)
        for (s, id) in sectionIDs.enumerated() {
            live.insert(id)
            let days: [Int]
            if let hit = dayCache[id], hit.version == versions[s] {
                days = hit.days
            } else {
                days = store.bucket(id)?.shown.map(LibraryDays.dayCounts) ?? []
                dayCache[id] = (versions[s], days)
            }
            // Until the photos agree with the month's count, the month shows plain rows.
            out.append(DaysMonthShape(items: counts[s], days: days.reduce(0, +) == counts[s] ? days : []))
        }
        if dayCache.count > live.count { dayCache = dayCache.filter { live.contains($0.key) } }
        daysModel.set(out)
    }

    /// Reloads `cv` and scrolls so the photo near the top of the screen stays where it was (months above it may have grown).
    private func reloadKeepingPlace(_ cv: UICollectionView) {
        let probe = CGPoint(x: cv.bounds.width / 2, y: cv.contentOffset.y + cv.bounds.height * 0.25)
        let found = anchor(in: cv, at: probe)
        let screenY = found.map { $0.frame.minY - cv.contentOffset.y }
        UIView.performWithoutAnimation {
            cv.reloadData()
            cv.layoutIfNeeded()
        }
        guard let found, let screenY, let target = slot(found.month, level: cv.tag), let f = frame(of: target, in: cv)
        else { return }
        let y = min(max(f.minY - screenY, -cv.contentInset.top), maxOffsetY(of: cv))
        if abs(y - cv.contentOffset.y) > 0.5 { cv.contentOffset.y = y }
    }

    /// Days: the photos of day `day` of month `section` (empty if the month isn't loaded).
    private func dayAssets(section: Int, day: Int) -> ArraySlice<Asset> {
        guard daysModel.months.indices.contains(section), sectionIDs.indices.contains(section) else { return [] }
        let days = daysModel.months[section].days
        guard days.indices.contains(day), let assets = store.bucket(sectionIDs[section])?.shown else { return [] }
        let start = LibraryDays.starts(days)[day]
        guard start + days[day] <= assets.count else { return [] }
        return assets[start..<(start + days[day])]
    }

    private func isDays(_ level: Int) -> Bool { LibraryLevels.order[level] == .days }
    private func isMosaic(_ level: Int) -> Bool { LibraryLevels.order[level].isMosaic }
    private func isYears(_ level: Int) -> Bool { LibraryLevels.order[level] == .years }

    /// A level's index path as a (month section, item) path. On Months the hero's first pick isn't a cell, so cells
    /// after it are one ahead of their cell index.
    private func monthPath(_ path: IndexPath, level: Int) -> IndexPath? {
        if isMosaic(level) {
            let infos = infos(level)
            guard infos.indices.contains(path.section) else { return nil }
            let info = infos[path.section]
            return info.hero && path.item >= info.heroIndex
                ? IndexPath(item: path.item + 1, section: path.section) : path
        }
        guard LibraryLevels.order[level] == .years else { return path }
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
        if isMosaic(level) {
            let infos = infos(level)
            guard infos.indices.contains(month.section) else { return nil }
            let info = infos[month.section]
            guard info.hero else { return .cell(month) }
            if month.item == info.heroIndex { return .hero(section: month.section) }
            return .cell(
                IndexPath(item: month.item > info.heroIndex ? month.item - 1 : month.item, section: month.section))
        }
        guard LibraryLevels.order[level] == .years else { return .cell(month) }
        guard yearOfMonth.indices.contains(month.section) else { return nil }
        return .cell(IndexPath(item: offsetInYear[month.section] + month.item, section: yearOfMonth[month.section]))
    }

    private func frame(of slot: Slot, in cv: UICollectionView) -> CGRect? {
        switch slot {
        case .cell(let path): cv.layoutAttributesForItem(at: path)?.frame
        case .hero(let section):
            layouts[cv.tag].layoutAttributesForSupplementaryView(
                ofKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: section))?.frame
        }
    }

    /// The photo under `content` (a point in the view's content coordinates), or the nearest visible one: its
    /// (month section, item) path and frame. On Months the hero counts.
    private func anchor(in cv: UICollectionView, at content: CGPoint) -> (month: IndexPath, frame: CGRect)? {
        let level = cv.tag
        let infos = infos(level)
        if let mosaicLayout = layouts[level] as? MosaicLayout, let section = mosaicLayout.heroSection(at: content),
            infos.indices.contains(section), let f = frame(of: .hero(section: section), in: cv)
        {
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
            if isMosaic(level) {
                for p in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) {
                    guard let f = frame(of: .hero(section: p.section), in: cv) else { continue }
                    let d = hypot(f.midX - content.x, f.midY - content.y)
                    if d < best { best = d; heroSection = p.section }
                }
            }
        }
        if let heroSection, infos.indices.contains(heroSection), let f = frame(of: .hero(section: heroSection), in: cv)
        {
            return (IndexPath(item: infos[heroSection].heroIndex, section: heroSection), f)
        }
        guard let path, let f = cv.layoutAttributesForItem(at: path)?.frame, let month = monthPath(path, level: level)
        else { return nil }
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

    private func maxPixel(forLevel index: Int) -> Int? { LibraryLevels.order[index].thumbnailMaxPixel }

    private func title(forSection section: Int) -> String {
        let id = sectionIDs[section]
        if let hit = titles[id] { return hit }
        guard let bucket = store.bucket(id) else { return "" }
        let text = monthFormatter.string(from: bucket.date)
        titles[id] = text
        return text
    }

    private func asset(at levelPath: IndexPath, in cv: UICollectionView) -> Asset? {
        guard let path = monthPath(levelPath, level: cv.tag), sectionIDs.indices.contains(path.section),
            let bucket = store.bucket(sectionIDs[path.section]),
            let assets = bucket.shown, assets.indices.contains(path.item)
        else { return nil }
        return assets[path.item]
    }

    // MARK: Date requests

    private func honorDateRequest() {
        guard isActive else { return }
        let landing =
            router.allPhotosAsset.map { DayLanding(day: $0.day, asset: $0) }
            ?? router.allPhotosDay.map { DayLanding(day: $0) }
        if let dayLoad, dayLoad.landing != landing {
            dayLoad.task.cancel()
            self.dayLoad = nil
        }
        if let landing {
            honorDayRequest(landing)
        } else {
            honorMonthRequest()
        }
    }

    private func honorDayRequest(_ landing: DayLanding) {
        guard didSetUp, !isBusy, dayLoad == nil,
            let days = LibraryLevels.order.firstIndex(of: .days)
        else { return }
        guard !sectionIDs.isEmpty || (landing.asset != nil && store.listLoaded) else { return }
        pendingTop = false
        if cur != days { show(level: days) }

        if let asset = landing.asset, revealAsset(asset, for: landing) { return }

        // Search months by their closest possible day. Only load a bucket that could improve the match.
        let day = LocalClock.startOfDay(landing.day)
        let candidates = sectionIDs.enumerated().compactMap {
            section, id -> (section: Int, bucket: TimelineBucket, closest: Date)? in
            guard let bucket = store.bucket(id), bucket.shownCount > 0 else { return nil }
            return (section, bucket, LibraryDays.closestDate(inMonth: bucket.date, to: day))
        }.sorted { LibraryDays.isCloser($0.closest, than: $1.closest, to: day) }

        var best: (path: IndexPath, date: Date)?
        for (section, bucket, closest) in candidates {
            if let best, !LibraryDays.isCloser(closest, than: best.date, to: day) { break }
            guard let assets = bucket.shown else {
                if bucket.failed && !bucket.isLoading { continue }
                loadBucket(bucket, for: landing)
                return
            }
            guard assets.count == counts[section] else { continue }
            let dates = LibraryDays.starts(daysModel.months[section].days).map {
                LocalClock.startOfDay(assets[$0].localDate)
            }
            guard let index = LibraryDays.nearestDayIndex(to: day, in: dates) else { continue }
            if best.map({ LibraryDays.isCloser(dates[index], than: $0.date, to: day) }) ?? true {
                best = (IndexPath(item: index, section: section), dates[index])
            }
        }

        if let best {
            scrollToHeader(DaysLayout.dayKind, at: best.path)
        } else if let (section, _, _) = candidates.first {
            scrollToHeader(UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))
        }
        router.allPhotosDay = nil
        if landing.asset != nil {
            router.allPhotosAsset = nil
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: "This item is unavailable in All photos")
            }
        }
    }

    /// Returns true when the tile was revealed, or will be once its month has loaded or the page has appeared.
    private func revealAsset(_ target: AllPhotosAssetTarget, for landing: DayLanding) -> Bool {
        for month in target.monthKeys {
            guard let bucket = store.shownBuckets.first(where: { LocalClock.monthKey($0.date) == month }),
                let section = sectionIDs.firstIndex(of: bucket.id)
            else { continue }
            guard let assets = bucket.shown else {
                if bucket.failed && !bucket.isLoading { continue }
                loadBucket(bucket, for: landing)
                return true
            }
            guard let item = target.item(in: assets), item < counts[section] else { continue }
            let path = IndexPath(item: item, section: section)
            let cv = current
            cv.layoutIfNeeded()
            guard let frame = cv.layoutAttributesForItem(at: path)?.frame else { continue }
            let visibleHeight = cv.bounds.height - cv.contentInset.bottom
            let y = min(max(frame.midY - visibleHeight / 2, -cv.contentInset.top), maxOffsetY(of: cv))
            cv.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            cv.layoutIfNeeded()
            want(sections: [section])
            // While the page slides in, only get into place. `viewDidAppear` asks again and shows which photo it is.
            guard hasAppeared else { return true }
            if let cell = cv.cellForItem(at: path) as? LibraryCell, cell.assetID == target.id {
                if let flight = router.takePhotoFlight(for: target.id) {
                    flight.land(in: cell)
                } else {
                    cell.highlightLanding(in: cv.bounds.width)
                }
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .layoutChanged, argument: cell)
                }
            }
            router.allPhotosAsset = nil
            return true
        }
        return false
    }

    private func loadBucket(_ bucket: TimelineBucket, for landing: DayLanding) {
        let store = self.store
        dayLoad = (
            landing,
            Task { [weak self] in
                await store.load(bucket)
                guard !Task.isCancelled, let self else { return }
                self.dayLoad = nil
                self.refreshSnapshotIfNeeded()
                self.honorDateRequest()
            }
        )
    }

    /// Scrolls the Months grid to the month `router.allPhotosMonth` names (or the nearest month with photos), then clears it.
    /// The request stays pending until the library has sections.
    private func honorMonthRequest() {
        guard didSetUp, !isBusy, let month = router.allPhotosMonth, !sectionIDs.isEmpty else { return }
        let months = LibraryLevels.order.firstIndex(of: .months) ?? 1
        // A mosaic level stays as it is (the request only needs a month word); other levels go to Months.
        if !isMosaic(cur) { show(level: months) }
        let keys = store.shownBuckets.map { LocalClock.monthKey($0.date) }
        guard let key = MonthJump.nearest(to: LocalClock.monthKey(month), in: keys),
            let section = keys.firstIndex(of: key)
        else { return }
        router.allPhotosMonth = nil
        scrollToHeader(UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))
    }

    private func scrollToHeader(_ kind: String, at path: IndexPath) {
        let cv = current
        cv.layoutIfNeeded()
        let header = layouts[cur].layoutAttributesForSupplementaryView(ofKind: kind, at: path)
        let y = header?.frame.minY ?? 0
        cv.contentOffset = CGPoint(x: 0, y: min(max(y, -cv.contentInset.top), maxOffsetY(of: cv)))
        want(sections: [path.section])
    }

    /// Puts a level's grid on top of the other grids but under the pinch pill, which must stay visible on every level.
    private func raiseGrid(_ cv: UICollectionView) {
        if pill.superview === view { view.insertSubview(cv, belowSubview: pill) } else { view.bringSubviewToFront(cv) }
    }

    /// Makes `index` the visible level without animation.
    private func show(level index: Int) {
        let cv = prepare(level: index)
        cv.isHidden = false
        cv.alpha = 1
        cv.transform = .identity
        raiseGrid(cv)
        for (i, other) in views.enumerated() where i != index { other.isHidden = true }
        cur = index
        onLevelChange(LibraryLevels.order[index])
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
        if selectionApplied[index] != selectionStamp {
            selectionApplied[index] = selectionStamp
            refreshSelection(in: cv, only: nil, animated: false)
        }
        return cv
    }

    private func maxOffsetY(of cv: UICollectionView) -> CGFloat {
        max(-cv.contentInset.top, cv.contentSize.height - cv.bounds.height + cv.contentInset.bottom)
    }

    // MARK: Selection

    /// `nil` outside select mode (no marks are drawn), otherwise whether the photo is selected.
    private func state(for id: String) -> Bool? { selection.isSelecting ? selection.contains(id) : nil }

    /// Paint drags only while selecting and not pinching.
    private func updateGestureEnabling() {
        let selecting = selection.isSelecting && !isBusy
        for (index, pan) in paintPans.enumerated() {
            let on = selecting && !isYears(index)
            if pan.isEnabled != on { pan.isEnabled = on }
        }
    }

    /// Select mode or the selection changed (a tap, a drag, the Select pill, the selection bar). Redraws only the visible
    /// cells whose state differs; other levels catch up through `selectionStamp` when they next show.
    func selectionChanged() {
        guard isViewLoaded else { return }
        let selecting = selection.isSelecting
        let ids = selection.ids
        let modeChanged = selecting != selectingShown
        let changed = modeChanged ? Set<String>() : LibrarySelectionDiff.changed(from: idsShown, to: ids)
        guard modeChanged || !changed.isEmpty else { return }
        selectingShown = selecting
        idsShown = ids
        selectionStamp &+= 1
        selectionApplied[cur] = selectionStamp
        updateGestureEnabling()
        refreshSelection(in: current, only: modeChanged ? nil : changed, animated: !modeChanged)
    }

    /// Redraws the selection marks of `cv`'s visible cells (those of `only`, or all), its heroes and its headers' Select all pills.
    private func refreshSelection(in cv: UICollectionView, only: Set<String>?, animated: Bool) {
        for case let cell as LibraryCell in cv.visibleCells {
            guard let id = cell.assetID, only?.contains(id) ?? true else { continue }
            cell.setSelected(state(for: id), animated: animated)
        }
        let level = cv.tag
        if isMosaic(level) {
            for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) {
                (cv.supplementaryView(forElementKind: MosaicLayout.heroKind, at: path) as? MosaicHeroView)?
                    .refreshSelection(animated: animated)
            }
        }
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            let state = selectAllState(section: path.section, level: level)
            let header = cv.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path)
            if let header = header as? MosaicMonthHeader {
                header.setSelectAll(state)
            } else if let header = header as? LibraryHeader {
                header.setSelectAll(state)
            }
        }
        if isDays(level) {
            for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: DaysLayout.dayKind) {
                (cv.supplementaryView(forElementKind: DaysLayout.dayKind, at: path) as? LibraryDayHeader)?.setSelectAll(
                    dayState(path))
            }
        }
    }

    /// The loaded photos under a header: one month (Days, Months) or a year's months (Years).
    private func sectionAssets(section: Int, level: Int) -> [[Asset]] {
        let months: Range<Int>
        if LibraryLevels.order[level] == .years {
            guard groupOffsets.indices.contains(section) else { return [] }
            months = groupFirstMonth[section]..<(groupFirstMonth[section] + groupOffsets[section].count)
        } else {
            months = section..<(section + 1)
        }
        return months.compactMap { sectionIDs.indices.contains($0) ? store.bucket(sectionIDs[$0])?.shown : nil }
    }

    private func selectAllState(section: Int, level: Int) -> LibrarySelectAllState {
        // Years has no selection (taps open the viewer), so its headers never offer Select all.
        guard selection.isSelecting, !isYears(level) else { return .hidden }
        return LibrarySelectAllState.of(
            ids: sectionAssets(section: section, level: level).lazy.flatMap { $0 }.map(\.id), selecting: true,
            isSelected: { self.selection.contains($0) })
    }

    private func selectAll(section: Int, level: Int) {
        let ids = sectionAssets(section: section, level: level).flatMap { $0.map(\.id) }
        guard !ids.isEmpty else { return }
        selection.selectAll(ids)
        selectionChanged()
    }

    private func dayState(_ path: IndexPath) -> LibrarySelectAllState {
        guard selection.isSelecting else { return .hidden }
        return LibrarySelectAllState.of(
            ids: dayAssets(section: path.section, day: path.item).lazy.map(\.id), selecting: true,
            isSelected: { self.selection.contains($0) })
    }

    private func selectDay(_ path: IndexPath) {
        let ids = dayAssets(section: path.section, day: path.item).map(\.id)
        guard !ids.isEmpty else { return }
        selection.selectAll(ids)
        selectionChanged()
    }

    /// ⌘A: select (or deselect) everything under the header at the top of the screen.
    @objc private func selectTopSection() {
        guard !isBusy, !isYears(cur), let month = topMonthSection(of: current), sectionIDs.indices.contains(month)
        else { return }
        let section = month
        let ids = sectionAssets(section: section, level: cur).flatMap { $0.map(\.id) }
        guard !ids.isEmpty else { return }
        selection.isSelecting = true
        selection.selectAll(ids)
        selectionChanged()
    }

    // MARK: Taps, long press, drag

    /// The photo under `point` (content coordinates of `cv`): a cell, or on Months the hero's photo on show.
    private func asset(atContent point: CGPoint, in cv: UICollectionView) -> Asset? {
        if let mosaicLayout = layouts[cv.tag] as? MosaicLayout, let section = mosaicLayout.heroSection(at: point) {
            return heroAsset(section: section, level: cv.tag)
        }
        guard let path = cv.indexPathForItem(at: point) else { return nil }
        return asset(at: path, in: cv)
    }

    private func heroAsset(section: Int, level: Int) -> Asset? {
        let infos = infos(level)
        guard infos.indices.contains(section), sectionIDs.indices.contains(section) else { return nil }
        let picks = infos[section].picks
        guard !picks.isEmpty else { return nil }
        return picks[min(heroShown[sectionIDs[section]] ?? 0, picks.count - 1)]
    }

    /// A tap on a photo: toggles it in select mode, otherwise opens the viewer.
    private func tapped(_ asset: Asset, source: UIView?, radius: CGFloat) {
        guard !isBusy, !suppressTaps else { return }
        // Years has no selection: a tap opens the viewer even while select mode is on elsewhere.
        if selection.isSelecting, !isYears(cur) {
            selection.toggle(asset.id)
            selectionChanged()
        } else {
            open(asset, from: source, radius: radius)
        }
    }

    /// Opens the viewer. The SwiftUI host registers the tile as the zoom transition's source first (a moment earlier,
    /// unless it already did).
    private func open(_ asset: Asset, from source: UIView?, radius: CGFloat) {
        guard !isBusy else { return }
        let present = { [weak self] in
            guard let self else { return }
            router.openViewer(asset, in: store)
        }
        guard let source, let parent = source.superview else {
            present()
            return
        }
        let zoom = LibraryZoomSource(id: asset.id, frame: parent.convert(source.frame, to: view), radius: radius)
        if scrubberState.zoomSource == zoom {
            present()
            return
        }
        scrubberState.zoomSource = zoom
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            present()
        }
    }

    /// Shared by every cell (so scrolling allocates nothing).
    private lazy var beginSelectingFromCell: (String) -> Void = { [weak self] id in self?.beginSelecting(with: id) }

    /// Starts select mode with one photo selected: the long press, and VoiceOver's "Select" action.
    private func beginSelecting(with id: String) {
        guard !selection.isSelecting, !isBusy else { return }
        Haptics.tap()
        selection.isSelecting = true
        selection.toggle(id)
        selectionChanged()
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard let cv = g.view as? UICollectionView else { return }
        switch g.state {
        case .began:
            guard !selection.isSelecting, !isBusy, !isYears(cv.tag),
                let a = asset(atContent: g.location(in: cv), in: cv)
            else { return }
            suppressTaps = true
            beginSelecting(with: a.id)
        case .ended, .cancelled, .failed:
            guard suppressTaps else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.suppressTaps = false }
        default:
            break
        }
    }

    @objc private func painted(_ g: UIPanGestureRecognizer) {
        guard let cv = g.view as? UICollectionView else { return }
        let p = g.location(in: cv)
        switch g.state {
        case .began:
            let t = g.translation(in: cv)
            if let a = asset(atContent: CGPoint(x: p.x - t.x, y: p.y - t.y), in: cv) { selection.beginPaint(at: a.id) }
            paint(at: p, in: cv)
        case .changed:
            paint(at: p, in: cv)
        case .ended, .cancelled, .failed:
            selection.endPaint()
        default:
            break
        }
    }

    private func paint(at point: CGPoint, in cv: UICollectionView) {
        guard !isBusy, let a = asset(atContent: point, in: cv) else { return }
        let before = selection.count
        selection.paint(a.id)
        if selection.count != before { selectionChanged() }
    }

    // MARK: Keyboard and scroll to top

    /// Space: preview the hovered, else the first selected, else the topmost photo.
    @objc private func quickLook() {
        guard !isBusy else { return }
        let target =
            hoveredAsset
            ?? selection.idsArray.first.flatMap { id in store.asset(id) }
            ?? topAsset()
        if let target { open(target, from: nil, radius: 0) }
    }

    private func topAsset() -> Asset? {
        let cv = current
        guard let found = anchor(in: cv, at: CGPoint(x: 8, y: cv.contentOffset.y + 8)),
            sectionIDs.indices.contains(found.month.section)
        else { return nil }
        return store.bucket(sectionIDs[found.month.section])?.shown?[safe: found.month.item]
    }

    /// Library tapped again while on All photos (`Router.allPhotosTopRequest`): back to the newest photos.
    private func handleTopRequest() {
        guard router.allPhotosTopRequest != lastTopRequest else { return }
        lastTopRequest = router.allPhotosTopRequest
        router.allPhotosMonth = nil
        router.allPhotosDay = nil
        router.allPhotosAsset = nil
        if isBusy { pendingTop = true } else { scrollToTop() }
    }

    /// The bottom bar's jump button (`Router.allPhotosJumpRequest`): the jump list, on the month at the top of the grid.
    private func handleJumpRequest() {
        guard router.allPhotosJumpRequest != lastJumpRequest else { return }
        lastJumpRequest = router.allPhotosJumpRequest
        guard let id = scrubberState.currentBucketID ?? sectionIDs.first else { return }
        openJumpList(from: id)
    }

    private func scrollToTop() {
        let cv = current
        cv.setContentOffset(CGPoint(x: 0, y: -cv.contentInset.top), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: Pointer (iPad)

    fileprivate func hoverRegion(in cv: UICollectionView, at point: CGPoint) -> UIPointerRegion? {
        guard isRegular, !isBusy, cv === current else { return nil }
        if let mosaicLayout = layouts[cv.tag] as? MosaicLayout, let section = mosaicLayout.heroSection(at: point),
            let hero = cv.supplementaryView(
                forElementKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: section))
        {
            hoveredAsset = heroAsset(section: section, level: cv.tag)
            hoverTarget = hero
            return UIPointerRegion(rect: hero.frame, identifier: "hero-\(section)" as NSString)
        }
        guard let path = cv.indexPathForItem(at: point), let cell = cv.cellForItem(at: path) else { return nil }
        hoveredAsset = asset(at: path, in: cv)
        hoverTarget = cell
        return UIPointerRegion(rect: cell.frame, identifier: "\(path.section)-\(path.item)" as NSString)
    }

    fileprivate func hoverStyle(in cv: UICollectionView) -> UIPointerStyle? {
        guard let target = hoverTarget else { return nil }
        let parameters = UIPreviewParameters()
        let radius =
            isMosaic(cv.tag)
            ? ZoomLevel.months.tileRadius : LibraryTileStyle.style(for: LibraryLevels.order[cv.tag]).radius
        parameters.visiblePath = UIBezierPath(roundedRect: target.bounds, cornerRadius: radius)
        return UIPointerStyle(effect: .lift(UITargetedPreview(view: target, parameters: parameters)))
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
        updateGestureEnabling()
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
        guard LibraryLevels.order.indices.contains(to) else { return false }
        let a = views[from]
        a.layer.removeAllAnimations()
        a.alpha = 1
        a.transform = .identity
        let content = CGPoint(x: viewportPoint.x + a.contentOffset.x, y: viewportPoint.y + a.contentOffset.y)
        guard let found = anchor(in: a, at: content), found.frame.width > 0 else { return false }
        let fa = found.frame
        let grab = CGPoint(
            x: min(1, max(0, (content.x - fa.minX) / fa.width)), y: min(1, max(0, (content.y - fa.minY) / fa.height)))
        let pointInFrom = CGPoint(x: fa.minX + grab.x * fa.width, y: fa.minY + grab.y * fa.height)

        let anchorPath = found.month
        guard let slotInB = slot(anchorPath, level: to) else { return false }
        showPill(pillText(for: anchorPath, from: from, to: to))

        // Place B so the anchor photo sits under the fingers, then show it behind A.
        let b = prepare(level: to)
        guard let fb = frame(of: slotInB, in: b), fb.width > 0 else { return false }
        let pointInTo = CGPoint(x: fb.minX + grab.x * fb.width, y: fb.minY + grab.y * fb.height)
        b.transform = .identity
        b.alpha = 0
        b.contentOffset = CGPoint(
            x: 0, y: min(max(pointInTo.y - viewportPoint.y, -b.contentInset.top), maxOffsetY(of: b)))
        b.isHidden = false
        view.insertSubview(b, belowSubview: a)
        step = Step(
            from: from, to: to, grab: grab, pointInFrom: pointInFrom, pointInTo: pointInTo,
            x0: viewportPoint.x, x1: pointInTo.x, r: tileSides[to] / tileSides[from])
        apply(progress: 0)
        return true
    }

    /// The transform that scales a pane by `k` about the grabbed point and puts that point at `target` on screen.
    private func paneTransform(_ pane: UICollectionView, k: CGFloat, point: CGPoint, target: CGPoint)
        -> CGAffineTransform
    {
        let c = CGPoint(x: pane.bounds.width / 2, y: pane.bounds.height / 2)
        let s = CGPoint(x: point.x - pane.contentOffset.x, y: point.y - pane.contentOffset.y)
        return CGAffineTransform(
            a: k, b: 0, c: 0, d: k, tx: target.x - c.x - k * (s.x - c.x), ty: target.y - c.y - k * (s.y - c.y))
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
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            pane.transform = .identity
        }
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
        raiseGrid(b)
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
        updateGestureEnabling()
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
        updateGestureEnabling()
        updateTopMonth(force: true)
        onLevelChange(LibraryLevels.order[cur])
        if storeIsDirty { applySnapshot(reload: true) }
        honorDateRequest()
        if pendingTop {
            pendingTop = false
            scrollToTop()
        }
    }

    // MARK: Scrubber

    /// The month section at the top edge of `cv`, from the layout's attributes for a thin strip (O(rows in the strip)).
    private func topMonthSection(of cv: UICollectionView) -> Int? {
        guard layouts.indices.contains(cv.tag), cv.bounds.width > 0 else { return nil }
        let years = LibraryLevels.order[cv.tag] == .years
        let strip = CGRect(x: 0, y: cv.contentOffset.y, width: cv.bounds.width, height: 8)
        guard let attributes = layouts[cv.tag].layoutAttributesForElements(in: strip) else { return nil }
        var best: Int?
        for a in attributes {
            let month: Int?
            if a.representedElementCategory == .supplementaryView {
                month =
                    years
                    ? (groupFirstMonth.indices.contains(a.indexPath.section)
                        ? groupFirstMonth[a.indexPath.section] : nil) : a.indexPath.section
            } else {
                month = monthPath(a.indexPath, level: cv.tag)?.section
            }
            if let month, month < (best ?? Int.max) { best = month }
        }
        return best
    }

    /// Publishes the top month to the scrubber, only when it changed (or `force`).
    private func updateTopMonth(force: Bool = false) {
        guard didSetUp, !isBusy || force, !sectionIDs.isEmpty, let section = topMonthSection(of: current),
            sectionIDs.indices.contains(section)
        else { return }
        guard force || section != lastTopSection else { return }
        lastTopSection = section
        if scrubberState.currentBucketID != sectionIDs[section] { scrubberState.currentBucketID = sectionIDs[section] }
    }

    /// Scrolls the current view to `bucket` at `fraction` through it (Years: the item offset inside the year section), without animation.
    private func scrub(to bucket: TimelineBucket, fraction: Double) {
        guard didSetUp, !isBusy, let month = sectionIDs.firstIndex(of: bucket.id) else { return }
        store.ensureLoaded(around: month, radius: 1)
        let cv = current
        if scrubNeedsLayout {
            scrubNeedsLayout = false
            cv.layoutIfNeeded()
        }
        let layout = layouts[cur]
        let years = LibraryLevels.order[cur] == .years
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
            y =
                layout.layoutAttributesForSupplementaryView(
                    ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))?.frame
                .minY
        }
        guard let y else { return }
        cv.contentOffset = CGPoint(x: 0, y: min(max(y, -cv.contentInset.top), maxOffsetY(of: cv)))
        lastTopSection = month
        scrubberState.currentBucketID = bucket.id
        want(sections: [month])
    }

    /// The finger left the scrubber: the Years tiles that skipped their photos while jumping fetch them now.
    private func scrubEnded() {
        guard isYears(cur) else { return }
        let pipeline = session.pipeline
        for case let cell as LibraryYearCell in current.visibleCells { cell.load(pipeline: pipeline) }
    }

    // MARK: Day headers

    private func dayHeader(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let header =
            cv.dequeueReusableSupplementaryView(
                ofKind: DaysLayout.dayKind, withReuseIdentifier: LibraryDayHeader.reuseID, for: path)
            as! LibraryDayHeader
        let assets = dayAssets(section: path.section, day: path.item)
        guard let first = assets.first else { return header }
        var places: [String] = []
        for a in assets {
            if let c = a.city, !places.contains(c) { places.append(c); if places.count == 2 { break } }
        }
        header.configure(date: first.localDate, places: places, count: assets.count)
        header.setSelectAll(dayState(path))
        header.onSelectAll = { [weak self] in self?.selectDay(path) }
        return header
    }

    // MARK: Mosaic views

    private func mosaicHeader(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let header =
            cv.dequeueReusableSupplementaryView(
                ofKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: MosaicMonthHeader.reuseID,
                for: path) as! MosaicMonthHeader
        guard sectionIDs.indices.contains(path.section), let bucket = store.bucket(sectionIDs[path.section]) else {
            return header
        }
        header.configure(
            word: LocalClock.string(bucket.date, .monthLong).lowercased(), lead: String(LocalClock.year(bucket.date)),
            count: bucket.shownCount, first: path.section == 0,
            direction: LocalClock.monthKey(bucket.date) % 2 == 0 ? 1 : -1
        )
        header.onTap = { [weak self] in self?.openJumpList(from: bucket.id) }
        let section = path.section, level = cv.tag
        header.setSelectAll(selectAllState(section: section, level: level))
        header.onSelectAll = { [weak self] in self?.selectAll(section: section, level: level) }
        if let y = layouts[cv.tag].layoutAttributesForSupplementaryView(
            ofKind: UICollectionView.elementKindSectionHeader, at: path)?.frame.minY
        {
            header.setParallax(minY: y - cv.contentOffset.y, enabled: !UIAccessibility.isReduceMotionEnabled)
        }
        return header
    }

    /// A year's header on Years: the same huge thin word as a month's, the year's photo count under it. Tapping it opens the
    /// jump list at the top month (a pinch never does).
    private func yearHeader(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let header =
            cv.dequeueReusableSupplementaryView(
                ofKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: MosaicMonthHeader.reuseID,
                for: path) as! MosaicMonthHeader
        let section = path.section
        guard groupYears.indices.contains(section), groupFirstMonth.indices.contains(section),
            sectionIDs.indices.contains(groupFirstMonth[section])
        else { return header }
        let year = groupYears[section]
        header.configure(
            word: String(year), lead: nil, count: groupCounts[section], first: section == 0,
            direction: year % 2 == 0 ? 1 : -1,
            hint: "tap the year to jump")
        header.setSelectAll(.hidden)
        let firstMonth = sectionIDs[groupFirstMonth[section]]
        header.onTap = { [weak self] in self?.openJumpList(from: firstMonth) }
        if let y = layouts[cv.tag].layoutAttributesForSupplementaryView(
            ofKind: UICollectionView.elementKindSectionHeader, at: path)?.frame.minY
        {
            header.setParallax(minY: y - cv.contentOffset.y, enabled: !UIAccessibility.isReduceMotionEnabled)
        }
        return header
    }

    private func heroView(_ cv: UICollectionView, at path: IndexPath) -> UICollectionReusableView {
        let view =
            cv.dequeueReusableSupplementaryView(
                ofKind: MosaicLayout.heroKind, withReuseIdentifier: MosaicHeroView.reuseID, for: path)
            as! MosaicHeroView
        configureHero(view, section: path.section, level: cv.tag)
        return view
    }

    private func configureHero(_ view: MosaicHeroView, section: Int, level: Int) {
        let infos = infos(level)
        guard sectionIDs.indices.contains(section), infos.indices.contains(section) else {
            view.showPlaceholder(); return
        }
        view.selectionState = { [weak self] asset in self?.state(for: asset.id) }
        view.onSelect = { [weak self] asset in self?.beginSelecting(with: asset.id) }
        let info = infos[section]
        let id = sectionIDs[section]
        guard !info.picks.isEmpty, let bucket = store.bucket(id) else {
            view.showPlaceholder()
            want(sections: [section])
            return
        }
        // Already showing these picks: leave it alone (no restart, no flash).
        if view.bucketID == id, view.picks.map(\.id) == info.picks.map(\.id) {
            view.refreshSelection(animated: false)
            return
        }
        session.pipeline.prefetch(info.picks.map(\.id), .preview)
        view.configure(
            bucketID: id, title: LocalClock.string(bucket.date, .monthLongYear), picks: info.picks,
            count: bucket.shownCount,
            index: heroShown[id] ?? 0, pipeline: session.pipeline)
        view.onTap = { [weak self, weak view] asset in
            self?.tapped(asset, source: view, radius: ZoomLevel.months.tileRadius)
        }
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
            guard
                let header = cv.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path)
                    as? MosaicMonthHeader
            else { continue }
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
        guard isMosaic(cur) else { return }
        if UIAccessibility.isReduceMotionEnabled {
            resetHeroes()
            return
        }
        guard !isBusy, !scrubberState.scrolling, !scrubberState.scrubbing,
            UIApplication.shared.applicationState == .active, view.window != nil
        else { return }
        let cv = current
        var heroes: [String: MosaicHeroView] = [:]
        var candidates: [(id: String, picks: Int, midY: CGFloat)] = []
        for path in cv.indexPathsForVisibleSupplementaryElements(ofKind: MosaicLayout.heroKind) {
            guard let hero = cv.supplementaryView(forElementKind: MosaicLayout.heroKind, at: path) as? MosaicHeroView,
                let id = hero.bucketID
            else { continue }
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
        if isMosaic(cur), !isBusy { current.reloadData() }
    }

    // MARK: Month pill

    /// What the pill says while a step runs: the date of the photo under the fingers when the step starts or lands on
    /// Days, the month and year otherwise.
    private func pillText(for month: IndexPath, from: Int, to: Int) -> String {
        guard LibraryLevels.order[from] == .days || LibraryLevels.order[to] == .days,
            sectionIDs.indices.contains(month.section),
            let asset = store.bucket(sectionIDs[month.section])?.shown?[safe: month.item]
        else {
            return title(forSection: month.section)
        }
        return LocalClock.string(asset.localDate, .dateLong)
    }

    private func showPill(_ text: String) {
        pill.text = text
        guard pill.alpha < 1 || pill.layer.animationKeys() != nil else { return }
        pill.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.pill.alpha = 1
        }
    }

    private func hidePill() {
        UIView.animate(withDuration: 0.3, delay: 0.4, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.pill.alpha = 0
        }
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
        weak var controller: LibraryGridController?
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
            raiseGrid(b)
            step = nil
            cur = to
            isCrossfading = false
            Haptics.tap()
            if !isPinching { finishGesture() }
        }
    }
}

// MARK: - Data source and delegates

extension LibraryGridController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout,
    UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate
{
    /// Days keeps its layout's header size; on Years the first header (the newest year) is taller, like the newest month's word.
    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        referenceSizeForHeaderInSection section: Int
    ) -> CGSize {
        guard let flow = collectionViewLayout as? UICollectionViewFlowLayout else { return .zero }
        guard isYears(collectionView.tag) else { return flow.headerReferenceSize }
        return CGSize(width: flow.headerReferenceSize.width, height: MosaicGeometry.headerHeight(first: section == 0))
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        LibraryLevels.order[collectionView.tag] == .years ? groupYears.count : sectionIDs.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if LibraryLevels.order[collectionView.tag] == .years {
            return groupCounts.indices.contains(section) ? groupCounts[section] : 0
        }
        if isMosaic(collectionView.tag) {
            let months = mosaics[collectionView.tag].model.months
            return months.indices.contains(section) ? months[section].items : 0
        }
        return counts.indices.contains(section) ? counts[section] : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        if isYears(collectionView.tag) { return yearCell(collectionView, at: indexPath) }
        let cell =
            collectionView.dequeueReusableCell(withReuseIdentifier: LibraryCell.reuseID, for: indexPath) as! LibraryCell
        let style = LibraryTileStyle.style(for: LibraryLevels.order[collectionView.tag])
        if let a = asset(at: indexPath, in: collectionView) {
            cell.onSelect = beginSelectingFromCell
            cell.configure(
                a, pipeline: session.pipeline, maxPixel: maxPixel(forLevel: collectionView.tag), style: style,
                selected: state(for: a.id))
        } else {
            cell.showPlaceholder(radius: style.radius)
            if let month = monthPath(indexPath, level: collectionView.tag) { want(sections: [month.section]) }
        }
        return cell
    }

    /// A Years tile: the light cell, no selection state. Photos load only when the scrubber isn't being dragged.
    private func yearCell(_ collectionView: UICollectionView, at indexPath: IndexPath) -> UICollectionViewCell {
        let cell =
            collectionView.dequeueReusableCell(withReuseIdentifier: LibraryYearCell.reuseID, for: indexPath)
            as! LibraryYearCell
        if let a = asset(at: indexPath, in: collectionView) {
            cell.configure(
                a, pipeline: session.pipeline, maxPixel: maxPixel(forLevel: collectionView.tag), tile: yearTile,
                loadsImages: !scrubberState.scrubbing)
        } else {
            cell.showPlaceholder()
            if let month = monthPath(indexPath, level: collectionView.tag) { want(sections: [month.section]) }
        }
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath
    ) -> UICollectionReusableView {
        let section = indexPath.section
        if isMosaic(collectionView.tag) {
            return kind == MosaicLayout.heroKind
                ? heroView(collectionView, at: indexPath) : mosaicHeader(collectionView, at: indexPath)
        }
        if isYears(collectionView.tag) { return yearHeader(collectionView, at: indexPath) }
        if kind == DaysLayout.dayKind { return dayHeader(collectionView, at: indexPath) }
        let header =
            collectionView.dequeueReusableSupplementaryView(
                ofKind: kind, withReuseIdentifier: LibraryHeader.reuseID, for: indexPath) as! LibraryHeader
        header.title = sectionIDs.indices.contains(section) ? title(forSection: section) : ""
        let level = collectionView.tag
        header.setSelectAll(selectAllState(section: section, level: level))
        header.onSelectAll = { [weak self] in self?.selectAll(section: section, level: level) }
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let a = asset(at: indexPath, in: collectionView) else { return }
        tapped(
            a, source: collectionView.cellForItem(at: indexPath),
            radius: LibraryTileStyle.style(for: LibraryLevels.order[collectionView.tag]).radius)
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let level = collectionView.tag
        want(sections: Set(indexPaths.compactMap { monthPath($0, level: level)?.section }))
        let px = maxPixel(forLevel: level)
        let pipeline = session.pipeline
        let years = isYears(level)
        let tile = yearTile
        for path in indexPaths {
            let key = PrefetchKey(level: level, section: path.section, item: path.item)
            guard prefetchTasks[key] == nil, let a = asset(at: path, in: collectionView) else { continue }
            let id = a.id
            if years {
                guard LibraryYearImages.cached(id, maxPixel: px, tile: tile) == nil else { continue }
                prefetchTasks[key] = Task {
                    _ = try? await LibraryYearImages.load(id, pipeline: pipeline, maxPixel: px, tile: tile)
                }
            } else {
                guard pipeline.cached(id, .thumbnail, maxPixel: px) == nil else { continue }
                prefetchTasks[key] = Task { _ = try? await pipeline.image(id, .thumbnail, maxPixel: px) }
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for path in indexPaths {
            prefetchTasks.removeValue(
                forKey: PrefetchKey(level: collectionView.tag, section: path.section, item: path.item))?.cancel()
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        prefetchTasks.removeValue(
            forKey: PrefetchKey(level: collectionView.tag, section: indexPath.section, item: indexPath.item))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === current, !isBusy else { return }
        if (scrollView.isDragging || scrollView.isDecelerating) && !scrubberState.scrolling {
            scrubberState.scrolling = true
        }
        updateTopMonth()
        if isMosaic(scrollView.tag) || isYears(scrollView.tag) { updateParallax() }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, scrollView === current { scrubberState.scrolling = false }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === current { scrubberState.scrolling = false }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
        -> Bool
    {
        // The paint drag and the scroll never run together; everything else (the pinch, the long press) may.
        !(g is UIPanGestureRecognizer && paintPans.contains { $0 === g })
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        // Years has no select mode: no long press, no drag-select.
        if g is UILongPressGestureRecognizer, let cv = g.view as? UICollectionView, isYears(cv.tag) { return false }
        // Not while the grid scrolls or a pinch runs: a long press is a deliberate hold on a still grid.
        if g is UILongPressGestureRecognizer, let cv = g.view as? UICollectionView,
            cv.isDragging || cv.isDecelerating || isBusy
        {
            return false
        }
        guard let paint = g as? UIPanGestureRecognizer, paintPans.contains(where: { $0 === paint }),
            let cv = paint.view as? UICollectionView
        else { return true }
        guard selection.isSelecting, !isBusy else { return false }
        let t = paint.translation(in: cv)
        guard LibraryDragSelect.startsPainting(translation: t) else { return false }
        let p = paint.location(in: cv)
        return asset(atContent: CGPoint(x: p.x - t.x, y: p.y - t.y), in: cv) != nil
    }

    /// While selecting, a scroll waits to see whether a drag is a paint (it isn't when it starts vertically).
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard selection.isSelecting, paintPans.contains(where: { $0 === g }), let cv = g.view as? UICollectionView,
            !isYears(cv.tag)
        else { return false }
        return other === cv.panGestureRecognizer
    }
}

extension LibraryGridController: UIPointerInteractionDelegate {
    func pointerInteraction(
        _ interaction: UIPointerInteraction, regionFor request: UIPointerRegionRequest, defaultRegion: UIPointerRegion
    ) -> UIPointerRegion? {
        guard let cv = interaction.view as? UICollectionView else { return nil }
        return hoverRegion(in: cv, at: request.location)
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        guard let cv = interaction.view as? UICollectionView else { return nil }
        return hoverStyle(in: cv)
    }
}

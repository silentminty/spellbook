import SwiftUI

/// The virtualized timeline grid used by All photos and Trash:
/// three zoom levels with one continuous pinch, a scrubber (left-edge year tabs on All photos),
/// lazy bucket loading, prefetch, tap/drag selection.
struct TimelineGrid<Header: View>: View {
    let store: TimelineStore
    @Binding var levelRaw: Int
    let selection: SelectionModel
    var allowsViewer = true
    /// The All photos mosaic: huge month and year words, a live hero tile per month.
    var mosaic = false
    /// Called when a month or year word is tapped, or when the user pinches out past Years.
    /// Receives the bucket id at the top of the grid, so the list can ring the month the grid was showing.
    var onOpenJumpList: (_ topBucketID: String?) -> Void = { _ in }
    /// Scroll to the month in `Router.allPhotosMonth` (All photos only; Trash leaves it alone).
    var honorsMonthRequests = false
    var bottomInset: CGFloat = 120
    @ViewBuilder var header: Header

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var layout = GridLayout.empty
    @State private var registry = RowFrameRegistry()
    @State private var pinchScale: CGFloat = 1
    @State private var pinchAnchor: UnitPoint = .center
    @State private var currentBucketID: String?
    @State private var pendingAnchor: (asset: String, unit: UnitPoint)?
    @State private var dragSelecting = false
    @State private var viewport: CGSize = .zero
    @State private var lastLevelRaw: Int?
    @State private var scrollActive = false
    @State private var scrubbing = false
    @State private var prefetcher = PrefetchScheduler()
    @State private var rebuilder = RebuildThrottle()
    @State private var layoutCache = LayoutCache()
    @State private var lastColumns = 0
    @State private var heroes = HeroClock()
    // Year tabs (All photos): the model, whether they show, and what keeps them showing.
    @State private var rail = YearRail(counts: [:])
    @State private var monthCounts: [Int: Int] = [:]
    @State private var railVisible = false
    @State private var railTouching = false
    @State private var edgePull = false

    private var level: ZoomLevel { ZoomLevel(rawValue: levelRaw) ?? .months }

    var body: some View {
        GeometryReader { geo in
            let regular = hSize == .regular
            let cols = level.columns(regular: regular)
            let pad: CGFloat = regular ? 20 : 10
            let spacing = level.spacing
            let tile = max(8, floor((geo.size.width - pad * 2 - spacing * CGFloat(cols - 1)) / CGFloat(cols)))
            let key = "\(levelRaw)|\(cols)|\(store.revision)|\(store.buckets.count)"

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        header.id("grid-top")
                        let actions = rowActions(rowsPerScreen: Int(geo.size.height / max(1, tile)) + 1)
                        ForEach(layout.rows) { row in
                            TimelineRowView(row: row, tile: tile, spacing: spacing, level: level, selection: selection, hoverEnabled: hSize == .regular,
                                            mosaic: mosaic, heroes: heroes, actions: actions)
                                .equatable()
                        }
                        if store.listLoaded && store.buckets.isEmpty {
                            emptyState
                        }
                    }
                    .padding(.horizontal, pad)
                    .padding(.bottom, bottomInset)
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(.named("gridViewport"))
                .scaleEffect(pinchScale, anchor: pinchAnchor)
                .simultaneousGesture(magnify(viewportHeight: geo.size.height))
                .simultaneousGesture(paintGesture, isEnabled: selection.isSelecting)
                .onScrollGeometryChange(for: Int.self) { g in Int(g.contentOffset.y / 24) } action: { _, _ in
                    if let b = registry.topBucket(), b != currentBucketID { currentBucketID = b }
                }
                .onScrollPhaseChange { _, phase in scrollActive = phase != .idle }
                .simultaneousGesture(edgeSwipe, isEnabled: mosaic && !selection.isSelecting)
                .overlay(alignment: .leading) {
                    if mosaic && !rail.isEmpty {
                        YearRailView(rail: rail, counts: monthCounts, palettes: session.palettes, currentKey: currentMonthKey,
                                     visible: railVisible,
                                     onLand: { key in landOnMonth(key, proxy: proxy) },
                                     onTouching: { railTouching = $0; scrubbing = $0 })
                        .padding(.vertical, 90)
                        .padding(.bottom, bottomInset - 60)
                    }
                }
                .overlay(alignment: .trailing) {
                    if !mosaic && !store.buckets.isEmpty {
                        TimelineScrubber(buckets: store.buckets, level: level, currentBucketID: currentBucketID,
                                         onScrub: { b, within in scrub(to: b, within: within, proxy: proxy) },
                                         onDragging: { scrubbing = $0 })
                        .padding(.vertical, 90)
                        .padding(.bottom, bottomInset - 60)
                    }
                }
                .onChange(of: key, initial: true) {
                    // Zoom changes rebuild at once. Months arriving while the library loads are batched,
                    // so a big library does not rebuild the whole grid once per month.
                    if lastLevelRaw != levelRaw || lastColumns != cols || layout.rows.isEmpty {
                        rebuild(proxy: proxy, level: level, columns: cols, tile: tile, spacing: spacing, pad: pad)
                    } else {
                        rebuilder.request {
                            // A zoom change since the request already rebuilt with the new data.
                            guard lastLevelRaw == levelRaw, lastColumns == cols else { return }
                            rebuild(proxy: proxy, level: level, columns: cols, tile: tile, spacing: spacing, pad: pad)
                        }
                    }
                }
                .onChange(of: store.revision, initial: true) { refreshRail() }
                .onChange(of: store.buckets.count) { refreshRail() }
                .onChange(of: router.allPhotosMonth, initial: true) { jumpToRequestedMonth(proxy: proxy) }
                .onChange(of: router.allPhotosTopRequest) { scrollToTop(proxy: proxy) }
                .onAppear { viewport = geo.size }
            }
        }
        .background {
            // ⌘A: select all in the section at the top of the screen.
            Group {
                Button("Select all in section") { selectTopSection() }
                    .keyboardShortcut("a", modifiers: .command)
                Button("Preview") { quickLook() }
                    .keyboardShortcut(.space, modifiers: [])
            }
            .opacity(0).frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .task(id: heroesAnimate) { await runHeroes() }
        .task(id: railActive) {
            // Shows while the grid scrolls or a finger is near; fades out 1.5 s after the last touch or scroll.
            if railActive { railVisible = true; return }
            try? await Task.sleep(for: .milliseconds(1500))
            if !Task.isCancelled { railVisible = false }
        }
        .onChange(of: selection.count) { _, n in
            guard hSize == .regular, allowsViewer else { return }
            if n == 1, let id = selection.idsArray.first {
                router.selectedAssetForInspector = store.loadedAssets.first { $0.id == id }
            } else if n == 0 {
                router.selectedAssetForInspector = nil
            }
        }
        .task {
            if !store.listLoaded { await store.loadList() }
            if let first = store.buckets.first { store.ensureLoaded(first) }
        }
    }

    // MARK: Layout

    private func rebuild(proxy: ScrollViewProxy, level: ZoomLevel, columns: Int, tile: CGFloat, spacing: CGFloat, pad: CGFloat) {
        // Segmented-control changes anchor on the topmost visible asset.
        if let last = lastLevelRaw, last != level.rawValue, pendingAnchor == nil, let a = registry.topAsset() {
            pendingAnchor = (a.id, UnitPoint(x: 0.5, y: 0.15))
        }
        lastLevelRaw = level.rawValue
        lastColumns = columns
        registry.tileSize = tile
        registry.spacing = spacing
        registry.leading = pad
        layout = GridLayout.build(store.buckets, level: level, columns: columns, mosaic: mosaic, cache: layoutCache)
        applyPendingAnchor(proxy: proxy)
        jumpToRequestedMonth(proxy: proxy)
    }

    // MARK: Rows

    private func rowActions(rowsPerScreen: Int) -> GridRowActions {
        GridRowActions(
            tap: { a in
                if selection.isSelecting {
                    selection.toggle(a.id)
                } else if allowsViewer {
                    router.openViewer(a, in: store.loadedAssets, followsTimeline: true)
                } else {
                    selection.isSelecting = true
                    selection.toggle(a.id)
                }
            },
            longPress: { a in
                guard !selection.isSelecting else { return }
                Haptics.tap()
                selection.isSelecting = true
                selection.toggle(a.id)
            },
            hover: { registry.hovered = $0 },
            sectionAssetIDs: { layout.assetIDs(inSection: $0) },
            frameChanged: { row, f in registry.frames[row.id] = (f, row) },
            rowGone: { registry.frames[$0.id] = nil },
            tilesAppeared: { row in rowAppeared(row, rowsPerScreen: rowsPerScreen) },
            placeholderAppeared: { row in
                store.ensureLoaded(row.bucket)
                if let i = store.index(of: row.bucket.id) { store.ensureLoaded(around: i, radius: 1) }
            },
            openJumpList: { Haptics.tick(); onOpenJumpList(currentBucketID) }
        )
    }

    private func rowAppeared(_ row: GridRow, rowsPerScreen: Int) {
        if let i = store.index(of: row.bucket.id) { store.ensureLoaded(around: i, radius: 2) }
        guard let idx = layout.rowIndex[row.id] else { return }
        prefetcher.request(center: idx) { center, forward in
            let rows = layout.rows
            let pipeline = session.pipeline
            let maxPixel = level.thumbnailMaxPixel
            let ids = PrefetchWindow.ids(rowCount: rows.count, center: center, reach: rowsPerScreen, limit: 160, forward: forward,
                                         assetIDs: { rows[$0].assets.map(\.id) },
                                         skip: { pipeline.cached($0, .thumbnail, maxPixel: maxPixel) != nil || pipeline.cached($0, .thumbnail) != nil })
            pipeline.setThumbnailWindow(ids, maxPixel: maxPixel)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: store.trashed ? "trash" : "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(Tokens.textTertiary)
            Text(store.trashed ? "Trash is empty" : "No photos yet").font(.title3.weight(.bold)).foregroundStyle(.white)
            if let e = store.error {
                Text(e).font(.footnote).foregroundStyle(Tokens.textSecondary).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.loadList() } }.buttonStyle(GlassPillStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    /// Space: preview the hovered (or selected, or topmost) asset.
    private func quickLook() {
        guard allowsViewer else { return }
        let target = registry.hovered
            ?? selection.idsArray.first.flatMap { id in store.loadedAssets.first { $0.id == id } }
            ?? registry.topAsset()
        if let a = target { router.openViewer(a, in: store.loadedAssets, followsTimeline: true) }
    }

    private func selectTopSection() {
        guard let id = registry.topRowID(), let i = layout.rowIndex[id], let ids = layout.assetIDs(inSection: layout.rows[i].section) else { return }
        selection.isSelecting = true
        selection.selectAll(ids)
    }

    // MARK: Scrub

    private func scrub(to b: TimelineBucket, within: Double, proxy: ScrollViewProxy) {
        if let i = store.index(of: b.id) { store.ensureLoaded(around: i, radius: 1) }
        var target = layout.bucketAnchors[b.id]
        if within > 0.05, let range = layout.bucketRanges[b.id], range.count > 1 {
            let i = range.lowerBound + Int(Double(range.count - 1) * within)
            target = layout.rows[i].id
        }
        if let target { proxy.scrollTo(target, anchor: .top) }
        currentBucketID = b.id
    }

    // MARK: Year tabs

    private var railActive: Bool { scrollActive || railTouching || edgePull }

    private var currentMonthKey: Int? {
        currentBucketID.flatMap { id in store.buckets.first { $0.id == id } }.map { LocalClock.monthKey($0.date) }
    }

    /// Counts per month for the tabs and the pulled-out panel. Runs per timeline revision, not per scroll frame.
    private func refreshRail() {
        guard mosaic else { return }
        var counts: [Int: Int] = [:]
        for b in store.buckets { counts[LocalClock.monthKey(b.date), default: 0] += b.count }
        guard counts != monthCounts else { return }
        monthCounts = counts
        rail = YearRail(counts: counts)
    }

    private func landOnMonth(_ key: Int, proxy: ScrollViewProxy) {
        guard let b = store.buckets.first(where: { LocalClock.monthKey($0.date) == key }) else { return }
        scrub(to: b, within: 0, proxy: proxy)
    }

    /// A swipe in from the leading edge (a 20 pt zone) brings the tabs out. Off while selecting, so it
    /// never fights drag-to-select.
    private var edgeSwipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("gridViewport"))
            .onChanged { v in
                guard v.startLocation.x < 20, v.translation.width > abs(v.translation.height) else { return }
                if !edgePull { edgePull = true }
            }
            .onEnded { _ in edgePull = false }
    }

    // MARK: Live hero tiles

    /// Heroes only move on the Months mosaic, while the app is active and Reduce Motion is off.
    private var heroesAnimate: Bool { mosaic && level == .months && !reduceMotion && scenePhase == .active }

    /// One timer for every hero: every few seconds it advances the (at most two) heroes nearest the center of
    /// the screen, unless the grid is scrolling. With nothing to animate the heroes rest on their first pick.
    private func runHeroes() async {
        guard heroesAnimate else { heroes.reset(); return }
        while !Task.isCancelled {
            try? await Task.sleep(for: HeroClock.interval)
            guard !Task.isCancelled else { return }
            if scrollActive || scrubbing || pinchScale != 1 { continue }
            heroes.advance(heroes.animating(viewportHeight: viewport.height))
        }
    }

    // MARK: Pinch — Days ↔ Months ↔ Years ↔ jump list, one continuous zoom

    private func magnify(viewportHeight: CGFloat) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { v in
                pinchAnchor = v.startAnchor
                pinchScale = min(2.4, max(0.45, v.magnification))
            }
            .onEnded { v in
                let m = v.magnification
                let anchor = registry.asset(at: v.startLocation) ?? registry.topAsset()
                let unit = UnitPoint(x: 0.5, y: min(0.9, max(0.05, v.startLocation.y / max(1, viewportHeight))))
                if m > 1.35, level == .days, let a = anchor, allowsViewer, !selection.isSelecting {
                    withAnimation(Motion.spring) { pinchScale = 1 }
                    Haptics.tap()
                    router.openViewer(a, in: store.loadedAssets, followsTimeline: true)
                    return
                }
                let pinch: ZoomStep.Pinch? = m > 1.15 ? .in : (m < 0.87 ? .out : nil)
                guard let pinch, let step = ZoomStep.after(pinch, at: .grid(level)) else {
                    withAnimation(Motion.spring) { pinchScale = 1 }
                    return
                }
                switch step {
                case .level(let target):
                    change(to: target, anchor: anchor?.id, unit: unit, fromScale: m)
                case .jumpList:
                    // Pinching out past Years: the grid stays where it is.
                    withAnimation(Motion.spring) { pinchScale = 1 }
                    if mosaic { Haptics.tap(); onOpenJumpList(currentBucketID) }
                }
            }
    }

    func change(to target: ZoomLevel, anchor: String?, unit: UnitPoint, fromScale m: CGFloat) {
        Haptics.tap()
        if let anchor { pendingAnchor = (anchor, unit) }
        let zoomingIn = target.rawValue > level.rawValue
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            levelRaw = target.rawValue
            // The new level starts at the scale that matches where the old one ended.
            pinchScale = reduceMotion ? 1 : (zoomingIn ? max(0.6, 1 / max(1, m) * 0.9) : min(1.6, 1 / min(1, m) * 1.05))
        }
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pinchScale = 1 }
    }

    /// Opens the month another screen asked for (Home's Color of your year): switches to Months, then scrolls
    /// to that month's header, or the nearest month with photos. The request stays pending until the layout
    /// has a section for it (this runs again on every layout change), then it is cleared.
    private func jumpToRequestedMonth(proxy: ScrollViewProxy) {
        guard honorsMonthRequests, let month = router.allPhotosMonth else { return }
        guard level == .months else {
            levelRaw = ZoomLevel.months.rawValue   // re-lays out the grid, which retries
            return
        }
        guard let key = MonthJump.nearest(to: LocalClock.monthKey(month), in: store.buckets.map { LocalClock.monthKey($0.date) }),
              let b = store.buckets.first(where: { LocalClock.monthKey($0.date) == key }),
              layout.bucketAnchors[b.id] != nil else { return }
        router.allPhotosMonth = nil
        scrub(to: b, within: 0, proxy: proxy)
        DispatchQueue.main.async { scrub(to: b, within: 0, proxy: proxy) }
    }

    /// Return to the newest photos when Library is selected again. The same request is set by the iPad sidebar.
    private func scrollToTop(proxy: ScrollViewProxy) {
        guard honorsMonthRequests, router.allPhotosTopRequest > 0 else { return }
        router.allPhotosMonth = nil
        if reduceMotion {
            proxy.scrollTo("grid-top", anchor: .top)
        } else {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo("grid-top", anchor: .top)
            }
        }
    }

    private func applyPendingAnchor(proxy: ScrollViewProxy) {
        guard let p = pendingAnchor else { return }
        pendingAnchor = nil
        guard let row = layout.rowID(containing: p.asset) else { return }
        proxy.scrollTo(row, anchor: p.unit)
        DispatchQueue.main.async { proxy.scrollTo(row, anchor: p.unit) }
    }

    // MARK: Drag across tiles to select

    private var paintGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("gridViewport"))
            .onChanged { v in
                if !dragSelecting {
                    // Only horizontal-starting drags paint; vertical drags scroll.
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    guard let a = registry.asset(at: v.startLocation) else { return }
                    dragSelecting = true
                    selection.beginPaint(at: a.id)
                }
                if let a = registry.asset(at: v.location) { selection.paint(a.id) }
            }
            .onEnded { _ in
                dragSelecting = false
                selection.endPaint()
            }
    }
}

/// Turns the stream of "a row appeared" events into at most a few prefetch windows per second,
/// each centered on the latest row and biased toward the scroll direction.
@MainActor final class PrefetchScheduler {
    private var pending: Task<Void, Never>?
    private var center = 0
    private var previous = 0

    func request(center: Int, perform: @escaping (_ center: Int, _ forward: Bool) -> Void) {
        self.center = center
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !Task.isCancelled else { return }
            pending = nil
            let forward = self.center >= previous
            previous = self.center
            perform(self.center, forward)
        }
    }

    deinit { pending?.cancel() }
}

/// Runs a rebuild at most every `interval`: the first request goes through at once,
/// requests made meanwhile collapse into one trailing run.
@MainActor final class RebuildThrottle {
    private var last = ContinuousClock.now - .seconds(10)
    private var pending: Task<Void, Never>?
    private var action: (() -> Void)?
    private let interval: Duration = .milliseconds(120)

    func request(_ perform: @escaping () -> Void) {
        action = perform
        guard pending == nil else { return }
        let wait = interval - (ContinuousClock.now - last)
        if wait <= .zero { fire(); return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, !Task.isCancelled else { return }
            pending = nil
            fire()
        }
    }

    private func fire() {
        last = .now
        let run = action
        action = nil
        run?()
    }

    deinit { pending?.cancel() }
}

/// Glass segmented control for Years / Months / Days.
struct ZoomLevelPicker: View {
    @Binding var levelRaw: Int
    @Environment(Ambient.self) private var ambient
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ZoomLevel.allCases) { l in
                Button {
                    withAnimation(Motion.snappy) { levelRaw = l.rawValue }
                    Haptics.tick()
                } label: {
                    Text(l.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(levelRaw == l.rawValue ? .black : .white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background {
                            if levelRaw == l.rawValue {
                                Capsule().fill(.white).matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(levelRaw == l.rawValue ? .isSelected : [])
            }
        }
        .padding(3)
        .glassCapsule(fill: 0.12)
        .frame(minHeight: 44)
    }
}

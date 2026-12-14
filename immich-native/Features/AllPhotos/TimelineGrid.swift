import SwiftUI

/// The virtualized timeline grid used by All photos and Trash:
/// three zoom levels with one continuous pinch, a right-edge scrubber,
/// lazy bucket loading, prefetch, tap/drag selection.
struct TimelineGrid<Header: View>: View {
    let store: TimelineStore
    @Binding var levelRaw: Int
    let selection: SelectionModel
    var allowsViewer = true
    /// Tell `Router.libraryScrolling` when this grid scrolls (All photos only).
    var reportsScroll = false
    /// Scroll to the month in `Router.allPhotosMonth` (All photos only; Trash leaves it alone).
    var honorsMonthRequests = false
    var bottomInset: CGFloat = 120
    @ViewBuilder var header: Header

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                        ForEach(layout.rows) { row in
                            rowView(row, tile: tile, spacing: spacing, rowsPerScreen: Int(geo.size.height / max(1, tile)) + 1)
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
                .overlay(alignment: .trailing) {
                    if !store.buckets.isEmpty {
                        TimelineScrubber(buckets: store.buckets, level: level, currentBucketID: currentBucketID,
                                         onScrub: { b, within in scrub(to: b, within: within, proxy: proxy) },
                                         onDragging: { scrubbing = $0 })
                        .padding(.vertical, 90)
                        .padding(.bottom, bottomInset - 60)
                    }
                }
                .onChange(of: key, initial: true) {
                    // Segmented-control changes anchor on the topmost visible asset.
                    if let last = lastLevelRaw, last != levelRaw, pendingAnchor == nil, let a = registry.topAsset() {
                        pendingAnchor = (a.id, UnitPoint(x: 0.5, y: 0.15))
                    }
                    lastLevelRaw = levelRaw
                    registry.tileSize = tile
                    registry.spacing = spacing
                    registry.leading = pad
                    layout = GridLayout.build(store.buckets, level: level, columns: cols)
                    applyPendingAnchor(proxy: proxy)
                    jumpToRequestedMonth(proxy: proxy)
                }
                .onChange(of: router.allPhotosMonth, initial: true) { jumpToRequestedMonth(proxy: proxy) }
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
        .onChange(of: scrollActive || scrubbing) { _, active in
            if reportsScroll { router.libraryScrolling = active }
        }
        .onDisappear { if reportsScroll { router.libraryScrolling = false } }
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

    // MARK: Rows

    @ViewBuilder
    private func rowView(_ row: GridRow, tile: CGFloat, spacing: CGFloat, rowsPerScreen: Int) -> some View {
        switch row.kind {
        case .yearHeader(let year, let count):
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: String(year)).titleStyle(40).tabular()
                Spacer()
                Text("\(count.formatted()) items").font(.label).foregroundStyle(Tokens.textSecondary)
                selectAllButton(row.section)
            }
            .padding(.top, 22).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
        case .monthHeader(let date, let count):
            HStack(alignment: .firstTextBaseline) {
                Text(LocalClock.string(date, .monthLong)).font(.title2.weight(.heavy)).tracking(-0.6).foregroundStyle(.white)
                Text(verbatim: String(LocalClock.year(date))).font(.title3.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                Spacer()
                Text("\(count.formatted())").font(.label).foregroundStyle(Tokens.textTertiary).tabular()
                selectAllButton(row.section)
            }
            .padding(.top, 18).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
        case .dayHeader(let date, let places, let count):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(LocalClock.string(date, .weekdayDayMonth)).font(.headline.weight(.bold)).foregroundStyle(.white)
                if !places.isEmpty {
                    Text(places.joined(separator: " · ")).font(.subheadline).foregroundStyle(Tokens.textSecondary).lineLimit(1)
                }
                Spacer()
                Text("\(count)").font(.label).foregroundStyle(Tokens.textTertiary).tabular()
                selectAllButton(row.section)
            }
            .padding(.top, 16).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
        case .tiles(let assets):
            HStack(spacing: spacing) {
                ForEach(assets) { a in tileButton(a, size: tile) }
            }
            .frame(height: tile, alignment: .leading)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("gridViewport")) } action: { f in
                registry.frames[row.id] = (f, assets, row.bucket.id)
            }
            .onAppear { rowAppeared(row, rowsPerScreen: rowsPerScreen) }
            .onDisappear { registry.frames[row.id] = nil }
        case .placeholder(let n):
            HStack(spacing: spacing) {
                ForEach(0..<n, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: level.tileRadius, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .frame(width: tile, height: tile)
                }
            }
            .frame(height: tile, alignment: .leading)
            .onAppear { store.ensureLoaded(row.bucket); if let i = store.index(of: row.bucket.id) { store.ensureLoaded(around: i, radius: 1) } }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func selectAllButton(_ section: String) -> some View {
        if selection.isSelecting, let ids = layout.sections[section], !ids.isEmpty {
            let all = Set(ids).isSubset(of: Set(ids.filter { selection.contains($0) }))
            Button(all ? "Deselect" : "Select all") { selection.selectAll(ids) }
                .font(.label)
                .padding(.horizontal, 10).frame(minHeight: 32)
                .glassCapsule(fill: 0.14)
                .foregroundStyle(.white)
                .frame(minHeight: 44)
        }
    }

    private func tileButton(_ a: Asset, size: CGFloat) -> some View {
        AssetTile(asset: a, size: size, radius: level.tileRadius, showBadges: level != .years,
                  selected: selection.isSelecting ? selection.contains(a.id) : nil)
            .onTapGesture {
                if selection.isSelecting {
                    selection.toggle(a.id)
                } else if allowsViewer {
                    router.openViewer(a, in: store.loadedAssets, followsTimeline: true)
                } else {
                    selection.isSelecting = true
                    selection.toggle(a.id)
                }
            }
            .onHover { inside in if inside { registry.hovered = a } }
            .onLongPressGesture(minimumDuration: 0.35) {
                guard !selection.isSelecting else { return }
                Haptics.tap()
                selection.isSelecting = true
                selection.toggle(a.id)
            }
    }

    private func rowAppeared(_ row: GridRow, rowsPerScreen: Int) {
        if let i = store.index(of: row.bucket.id) { store.ensureLoaded(around: i, radius: 2) }
        guard let idx = layout.rowIndex[row.id] else { return }
        // Prefetch thumbnails ±2 screens.
        let lo = max(0, idx - rowsPerScreen * 2), hi = min(layout.rows.count - 1, idx + rowsPerScreen * 2)
        guard lo <= hi else { return }
        var ids: [String] = []
        for r in lo...hi where r % 3 == idx % 3 { ids.append(contentsOf: layout.rows[r].assets.map(\.id)) }
        session.pipeline.prefetch(ids, .thumbnail)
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
        guard let id = registry.topRowID(), let i = layout.rowIndex[id], let ids = layout.sections[layout.rows[i].section] else { return }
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

    // MARK: Pinch — one continuous zoom: years → months → days → photo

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
                let target: ZoomLevel? = m > 1.15 ? level.zoomedIn : (m < 0.87 ? level.zoomedOut : nil)
                guard let target else {
                    withAnimation(Motion.spring) { pinchScale = 1 }
                    return
                }
                change(to: target, anchor: anchor?.id, unit: unit, fromScale: m)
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

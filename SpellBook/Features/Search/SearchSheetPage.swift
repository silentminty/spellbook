import SwiftUI

/// Search: the bubbles, and once something is searched for, the photos on a glass sheet over the lower part of
/// the page.
///
/// It is all one scroll view, so one drag raises the sheet and goes on into the photos, and dragging down from the top
/// of the photos brings the bubbles back. `SearchSheet` says where it comes to rest.
struct SearchSheetPage<Examples: View>: View {
    let model: SearchModel
    var focused: FocusState<Bool>.Binding
    /// How the page was left, if it comes back after a spell was opened from one of its photos.
    let kept: SearchPage?
    let openViewer: (Asset) -> Void
    let close: () -> Void
    /// What stands in the bubbles' place when there are none.
    @ViewBuilder let examples: () -> Examples

    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sheet: SearchSheet
    @State private var position = ScrollPosition()
    /// Where the scroll view is. Not state: it changes with every frame, and only snapping and saving ask for it.
    @State private var scroll = SearchSheetScroll()
    /// The photos have the page.
    @State private var isFull = false
    /// Nothing is scrolled up past the top.
    @State private var isAtTop = true
    /// The scroll view's height, with what lies under the bottom bar.
    @State private var scrollHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 54
    /// The results (`SearchModel.generation`) that have finished blooming, or were scrolled before that.
    @State private var bloomed: Int
    /// Where the page is to be scrolled, once it is tall enough to get there.
    @State private var wanted: Wanted?
    /// How far the page can be scrolled now.
    @State private var reach: CGFloat = 0
    /// Under Reduce Motion the page fades over a jump instead of sliding.
    @State private var opacity = 1.0
    /// The height of what stands before the photos on the full page.
    @State private var shapeHeight: CGFloat = 0
    @State private var prefetcher = PrefetchScheduler()

    init(
        model: SearchModel, focused: FocusState<Bool>.Binding, kept: SearchPage?,
        openViewer: @escaping (Asset) -> Void, close: @escaping () -> Void,
        @ViewBuilder examples: @escaping () -> Examples
    ) {
        self.model = model
        self.focused = focused
        self.kept = kept
        self.openViewer = openViewer
        self.close = close
        self.examples = examples
        _sheet = State(initialValue: kept?.sheet ?? SearchSheet())
        _bloomed = State(initialValue: kept?.model.generation ?? 0)
        // A page that comes back goes to where it was; one opened for words that were given goes to the photos.
        _wanted = State(initialValue: kept.map { .offset($0.offset) } ?? (model.openings > 0 ? .full : nil))
    }

    private enum Wanted {
        case full
        case offset(CGFloat)
    }

    private var hasSheet: Bool { model.hasQuery }

    private var canReachWanted: Bool {
        guard sheet.isMeasured else { return false }
        return switch wanted {
        case .full: hasSheet && reach >= sheet.full - 1
        // The last stretch before the end is what the bottom bar covers.
        case .offset(let offset): reach >= offset - barHeight - 8 - sheet.bottomInset
        case nil: false
        }
    }

    private var showsFull: Bool { isFull && hasSheet }

    private var photos: [Asset] { model.shownResults.filter { !session.actions.removedIDs.contains($0.id) } }

    private var regular: Bool { widthClass == .regular }
    private var gridLayout: SearchPhotoGrid { SearchPhotoGrid(width: gridWidth, regular: regular) }

    /// What the grid under the large photo and its neighbors shows.
    private struct Grid: Equatable {
        let generation: Int
        let ids: [String]
    }

    private var gridWidth: CGFloat { max(0, sheet.width - 32) }

    private var selections: [SearchSelection] { model.selections }

    /// The bubbles' space while nothing is searched for. A strip stays free below them.
    private var startHeight: CGFloat { max(340, sheet.page - sheet.header - barHeight - (regular ? 112 : 100)) }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    sheet.header = $0
                }
            ZStack(alignment: .top) {
                scrollView
                if model.isSearching || (model.isListening && photos.isEmpty) {
                    ScanSweep().allowsHitTesting(false)
                }
            }
        }
        .opacity(opacity)
        .safeAreaInset(edge: .bottom) { bar }
        .background {
            GeometryReader { g in
                // The width too is measured here, where nothing on the page can widen it.
                Color.clear.onChange(
                    of: [g.size.width, g.size.height, g.safeAreaInsets.top, g.safeAreaInsets.bottom], initial: true
                ) {
                    sheet.width = g.size.width
                    sheet.page = g.size.height
                    sheet.topInset = g.safeAreaInsets.top
                    sheet.bottomInset = g.safeAreaInsets.bottom
                }
            }
            .ignoresSafeArea(.keyboard)
        }
        .onChange(of: sheet) { router.searchPage?.sheet = sheet }
        .onChange(of: focused.wrappedValue) { if focused.wrappedValue { model.startEditing() } }
        .onChange(of: model.openings) { wanted = .full }
        .task(id: canReachWanted) {
            guard canReachWanted else { return }
            await Task.yield()
            guard !Task.isCancelled, let wanted else { return }
            self.wanted = nil
            switch wanted {
            case .full: if scroll.offset < sheet.full - 1 { move(to: sheet.full) }
            case .offset(let offset): position.scrollTo(y: offset)
            }
        }
        .task(id: model.generation) {
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            bloomed = model.generation
        }
        .onChange(of: model.generation) {
            // New results are read from their top.
            if scroll.offset > sheet.full + 1 { position.scrollTo(y: sheet.full) }
        }
        // Once for a search, not again when a better one replaces its photos.
        .onChange(of: model.reports) {
            let count = photos.count
            AccessibilityNotification.Announcement(count == 0 ? "No matches" : "\(count) photos").post()
        }
        .onChange(of: hasSheet) {
            guard !hasSheet else { return }
            wanted = nil
            position.scrollTo(y: 0)
        }
    }

    /// Takes the sheet to the full page (`sheet.full`) or back (0).
    private func move(to offset: CGFloat) {
        scroll.isDragged = false
        // The chips leave before the way down, not in the middle of it.
        if offset == 0 { isFull = false }
        if reduceMotion {
            opacity = 0
            position.scrollTo(y: offset)
            withAnimation(Motion.fade) { opacity = 1 }
        } else {
            withAnimation(Motion.spring) { position.scrollTo(y: offset) }
        }
    }

    private func open(_ asset: Asset) {
        model.touched()
        model.wasUseful(photo: asset)
        router.searchPage?.offset = scroll.offset
        openViewer(asset)
    }

    /// "More like this" for a held photo. Nil when the server has no Smart search.
    private var like: ((Asset) -> Void)? {
        guard session.features.smartSearch else { return nil }
        return { push(.similar(SimilarPhotos(photo: $0, session: session))) }
    }

    /// Opens a page over Search; back comes to the same place.
    private func push(_ route: Route) {
        model.touched()
        focused.wrappedValue = false
        router.searchPage?.offset = scroll.offset
        router.searchPath.append(route)
    }

    /// Photos that load later go where their dates put them. The page moves with the ones it shows.
    private func keepPlace(from old: Grid, to new: Grid) {
        let step = gridLayout.side + SearchPhotoGrid.spacing
        guard model.newestFirst, old.generation == new.generation, scroll.gridTop < 0 else { return }
        let rows = SearchShape.rowsAdded(
            above: Int(-scroll.gridTop / step), columns: gridLayout.columns, from: old.ids, to: new.ids)
        if rows != 0 { position.scrollTo(y: scroll.offset + CGFloat(rows) * step) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            if regular { closeButton }
            VStack(alignment: .leading, spacing: 4) {
                Text(showsFull && model.sentence == nil ? selections.first?.name ?? "Search" : "Search").titleStyle(
                    58, lines: 1)
                Text(subtitle)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
            }
            .contentTransition(.opacity)
            .animation(Motion.fade, value: showsFull)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .modifier(SearchSheetActions(isOn: hasSheet, isFull: showsFull, move: move, full: sheet.full))
            Spacer(minLength: 8)
            if !regular { closeButton }
        }
    }

    private var closeButton: some View {
        GlassIconButton(systemName: "xmark", label: "Close", action: close)
            .keyboardShortcut(.cancelAction)
    }

    private var subtitle: String {
        let mode = model.mode == .smart ? nil : model.mode.title
        let newest = model.newestFirst && model.canSortNewest
        // The sentence itself stands under this line.
        if showsFull && model.sentence != nil { return "Say it the way you remember it" }
        if showsFull { return SearchSelection.subtitle(selections, mode: mode, newest: newest) }
        return mode.map { "Searching \($0.lowercased())" } ?? "Tap what you remember"
    }

    // MARK: Scroll view

    private var scrollView: some View {
        let full = hasSheet ? sheet.full : 0
        return ScrollView {
            VStack(spacing: 0) {
                if sheet.isMeasured { bubbles }
                if !hasSheet && sheet.isMeasured {
                    SearchKeptRow(regular: regular) { model.open($0) }.padding(.top, 8)
                }
                if hasSheet && sheet.isMeasured {
                    VStack(spacing: 0) {
                        sheetTitle
                        results
                    }
                    .transition(
                        reduceMotion ? .opacity : .offset(y: sheet.screen * 0.4).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? Motion.fade : Motion.spring, value: hasSheet)
        }
        .scrollIndicators(.hidden)
        // A selected bubble's glow may reach over the edge, as long as nothing has been scrolled past it.
        .scrollClipDisabled(isAtTop)
        .scrollTargetBehavior(SearchSheetSnap(scroll: scroll, full: full))
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentOffset.y + $0.contentInsets.top
        } action: { _, offset in
            scroll.offset = offset
        }
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentOffset.y + $0.contentInsets.top <= 1
        } action: { _, value in
            isAtTop = value
        }
        // The chips come once the sheet has arrived, and stay until it is well on its way down: what they add to the
        // bottom inset would stop a scroll that is still on its way up.
        .onScrollGeometryChange(for: Int.self) {
            let offset = $0.contentOffset.y + $0.contentInsets.top
            // What the keyboard and the chips add at the bottom can move a resting page a few points.
            return full <= 0 || offset < full * 0.75 ? 0 : offset < full - 16 ? 1 : 2
        } action: { _, zone in
            if zone != 1 { withAnimation(Motion.snappy) { isFull = zone == 2 } }
        }
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.containerSize.height
        } action: { _, height in
            scrollHeight = height
        }
        // A scroll asked for stops where the content ends, without the inset under the bar.
        .onScrollGeometryChange(for: CGFloat.self) {
            ($0.contentSize.height - $0.containerSize.height).rounded()
        } action: { _, value in
            reach = value
        }
        .onScrollPhaseChange { before, phase in
            // Tiles that come up under the finger are there at once.
            if phase == .interacting, bloomed != model.generation { bloomed = model.generation }
            // A finger on the page, to scroll, to drag the sheet or to hold a photo: what is there stays.
            if phase == .tracking || phase == .interacting { model.touched() }
            if phase == .tracking || (phase == .interacting && before != .tracking) { scroll.start = scroll.offset }
            if phase == .interacting {
                // The finger decides now.
                wanted = nil
                scroll.isDragged = true
                scroll.released = nil
            } else if phase == .idle {
                scroll.isDragged = false
            }
            guard before != phase, phase == .idle else { return }
            // A finger that stops a glide and lifts again leaves the sheet wherever it was.
            if before != .animating, hasSheet, scroll.offset > 1, scroll.offset < sheet.full - 16,
                reach >= sheet.full - 1
            {
                move(to: scroll.offset > sheet.full / 2 ? sheet.full : 0)
            }
            router.searchPage?.offset = scroll.offset
        }
    }

    private var bubbles: some View {
        let height = hasSheet ? sheet.bubbles : startHeight
        let full = sheet.full
        let hasSheet = hasSheet
        return SearchStartView(
            model: model, size: CGSize(width: max(0, sheet.width - 16), height: height), isCompact: hasSheet,
            none: examples
        )
        .frame(height: height, alignment: .top)
        .frame(maxWidth: .infinity)
        // They go as the photos come over their place.
        .visualEffect { content, proxy in
            content.opacity(hasSheet ? min(max(1 + proxy.frame(in: .scrollView).minY / full, 0), 1) : 1)
        }
        .motionRests(showsFull)
        .accessibilityHidden(showsFull)
    }

    private var sheetTitle: some View {
        let bubbles = sheet.bubbles
        let title = sheet.title
        return VStack(spacing: 6) {
            Capsule().fill(Color.white.opacity(0.5)).frame(width: 40, height: 5)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                Text(selections.map(\.name).joined(separator: ", "))
                    .font(.title2.weight(.light))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(SearchSheetActions(isOn: true, isFull: showsFull, move: move, full: sheet.full))
                SearchKeepButton(model: model)
                    // At full height it stands with the chips.
                    .accessibilityHidden(showsFull)
            }
        }
        .padding(.leading, 20).padding(.trailing, 14).padding(.top, 8).padding(.bottom, 11)
        .frame(minHeight: 74, alignment: .top)
        .background(alignment: .top) {
            // The glass hangs from here to below the screen, under the photos.
            SearchSheetGlass().frame(height: sheet.screen)
        }
        // At full height the page is an ordinary one: the glass and this title are gone.
        .visualEffect { content, proxy in
            content.opacity(min(max((proxy.frame(in: .scrollView).minY + title) / (bubbles * 0.5), 0), 1))
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            sheet.title = $0
        }
    }

    // MARK: Photos

    private var results: some View {
        let photos = photos
        let full = sheet.full
        let shapeHeight = shapeHeight
        return VStack(spacing: 0) {
            shape
            found(photos, layout: gridLayout)
                // Half way up, the sheet starts with the photos; the rest unfolds above them as it rises.
                .visualEffect { content, proxy in
                    let folded = min(max((proxy.frame(in: .scrollView).minY - shapeHeight) / full, 0), 1)
                    return content.offset(y: -shapeHeight * folded)
                }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        // Also with few photos the page can go all the way up.
        .frame(maxWidth: .infinity, minHeight: scrollHeight, alignment: .top)
        .modifier(SearchSheetActions(isOn: true, isFull: showsFull, move: move, full: sheet.full))
    }

    private var shape: some View {
        let full = sheet.full
        return SearchShapeHeader(
            model: model, width: gridWidth, height: regular ? 300 : 252, push: push,
            edit: { focused.wrappedValue = true }
        )
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            shapeHeight = $0
        }
        .visualEffect { content, proxy in
            content.opacity(1 - min(max(proxy.frame(in: .scrollView).minY / full, 0), 1))
        }
        .motionRests(!showsFull || !router.searchPath.isEmpty || router.searchViewer != nil)
        .allowsHitTesting(showsFull)
        .accessibilityHidden(!showsFull)
    }

    private func found(_ photos: [Asset], layout: SearchPhotoGrid) -> some View {
        let newest = model.newestFirst && model.canSortNewest
        let grid = Array(photos.dropFirst(layout.topCount))
        return VStack(spacing: 14) {
            if let error = model.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(
                        Color(hex: 0xFFB4A8))
                    Spacer()
                    Button("Retry") { model.retry() }.buttonStyle(GlassPillStyle()).frame(minHeight: Tokens.tapTarget)
                }
            }
            if model.searchedOnce && photos.isEmpty && !model.isSearching && !model.isListening && model.error == nil {
                Text("No matches. Try other words or another mode.").font(.callout).foregroundStyle(
                    Tokens.textSecondary
                ).padding(.top, 8)
            }
            VStack(spacing: SearchPhotoGrid.spacing) {
                if !photos.isEmpty {
                    SearchTopPhotos(
                        photos: Array(photos.prefix(layout.topCount)), layout: layout, isNewest: newest, like: like,
                        open: open
                    )
                    .id("top-\(model.generation)-\(newest)")
                }
                SearchFaces(model: model).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                VStack(spacing: SearchPhotoGrid.spacing) {
                    SearchResultsGrid(
                        model: model, items: grid, layout: layout, blooms: bloomed != model.generation,
                        hovers: false, prefetcher: prefetcher, spinnerAsks: newest, like: like, open: open)
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .scrollView).minY
                } action: {
                    scroll.gridTop = $0
                }
            }
        }
        .onChange(of: Grid(generation: model.generation, ids: grid.map(\.id))) { keepPlace(from: $0, to: $1) }
    }

    // MARK: Bottom bar

    private var bar: some View {
        VStack(spacing: 8) {
            if focused.wrappedValue, model.text.isEmpty, !session.search.recents.isEmpty {
                SearchRecents(recents: session.search.recents) {
                    model.type($0)
                    model.submit()
                } clear: {
                    session.search.clearRecents()
                }
            }
            if showsFull {
                SearchSelectionChips(model: model, selections: selections) { model.remove($0) }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            SearchBar(model: model, focused: focused)
                // Dark behind the glass, so that it reads over any photo.
                .background(Capsule().fill(Color(hex: 0x14161E, opacity: hasSheet ? 0.62 : 0)))
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    barHeight = $0
                }
        }
        .frame(maxWidth: regular ? 560 : nil)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .background {
            if showsFull {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0), .init(color: Tokens.ground.opacity(0.94), location: 0.6),
                    ], startPoint: .top, endPoint: .bottom
                )
                .padding(.top, -56)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }
}

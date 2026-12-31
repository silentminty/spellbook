import SwiftUI

/// On the sheet one drag raises the photos and continues into them. In the panel
/// the same results start fully open.
struct SearchSheetPage<Examples: View>: View {
    let model: SearchModel
    var focused: FocusState<Bool>.Binding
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
    @State private var visibleHeight: CGFloat = 0
    @State private var gridFrame: CGRect?
    @State private var lastPlace: SearchPlace?

    init(
        model: SearchModel, focused: FocusState<Bool>.Binding, kept: SearchPage?,
        openViewer: @escaping (Asset) -> Void, close: @escaping () -> Void,
        @ViewBuilder examples: @escaping () -> Examples
    ) {
        self.model = model
        self.focused = focused
        self.openViewer = openViewer
        self.close = close
        self.examples = examples
        _sheet = State(initialValue: kept?.sheet ?? SearchSheet())
        _bloomed = State(initialValue: kept?.model.generation ?? 0)
        // A page that comes back goes to where it was; one opened for words that were given goes to the photos.
        _lastPlace = State(initialValue: kept?.place)
        _wanted = State(initialValue: kept?.place.map(Wanted.restore) ?? (model.openings > 0 ? .full : nil))
    }

    private enum Wanted {
        case full
        case restore(SearchPlace)
    }

    private var hasSheet: Bool { model.hasQuery }

    private var layout: SearchLayout {
        SearchLayout(sheet: sheet, regular: regular, searching: hasSheet, fieldHeight: barHeight)
    }

    /// Only the field follows the keyboard. The last photo can scroll above it.
    private var keyboard: CGFloat { visibleHeight > 0 ? max(0, sheet.page - visibleHeight) : 0 }

    private var beside: Bool { layout.beside }
    private var fullOffset: CGFloat { beside ? 0 : sheet.full }
    private var showsFull: Bool { !beside && isFull && hasSheet }

    private var destination: CGFloat? {
        guard sheet.isMeasured, hasSheet else { return nil }
        switch wanted {
        case .full:
            return beside ? 0 : (reach >= sheet.full - 1 ? sheet.full : nil)
        case .restore(let place):
            guard let gridFrame, abs(gridFrame.width - gridWidth) < 1, scrollHeight > 0 else { return nil }
            // The previous scroll view can still report its geometry during a turn.
            let gridStart = fullOffset + shapeHeight + gridFrame.minY
            let target = place.target(full: fullOffset, grid: gridLayout, gridStart: gridStart, ids: photos.map(\.id))
            let inset = beside ? 0 : barHeight + 8 + sheet.bottomInset
            return min(target, max(0, reach + inset))
        case nil: return nil
        }
    }

    private func rememberPlace() {
        guard case nil = wanted, hasSheet else { return }
        let place = SearchPlace(
            offset: scroll.offset, full: fullOffset, grid: gridLayout, gridTop: scroll.gridTop, ids: photos.map(\.id))
        lastPlace = place
        router.searchPage?.place = place
    }

    private var photos: [Asset] { model.shownResults.filter { !session.actions.removedIDs.contains($0.id) } }

    private var regular: Bool { widthClass == .regular }
    private var gridLayout: SearchPhotoGrid { SearchPhotoGrid(width: gridWidth, regular: regular) }

    private var gridWidth: CGFloat { max(0, (layout.panel?.width ?? sheet.width) - 32) }

    private var selections: [SearchSelection] { model.selections }

    private var fieldChips: [SearchSelection] {
        guard beside else { return showsFull ? selections : [] }
        // Until the bubbles have their spots, nothing is known to be missing from them.
        guard hasSheet, model.following.board != nil || session.search.bubbles?.isEmpty != false else { return [] }
        return SearchSelection.besideChips(
            selections, board: model.following.board, chips: model.chips, remainder: model.remainder)
    }

    var body: some View {
        Group {
            if beside {
                widePage
            } else {
                sheetPage
            }
        }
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
        .onChange(of: model.openings) {
            if !beside { wanted = .full }
        }
        .onChange(of: [sheet.width, sheet.page, gridWidth, fullOffset]) {
            guard hasSheet, let lastPlace else { return }
            wanted = .restore(lastPlace)
        }
        .onAppear {
            if let place = router.searchPage?.place, hasSheet {
                lastPlace = place
                wanted = .restore(place)
            }
        }
        .task(id: destination) {
            guard let destination else { return }
            await Task.yield()
            guard !Task.isCancelled, let wanted else { return }
            self.wanted = nil
            switch wanted {
            case .full:
                if !beside && scroll.offset < sheet.full - 1 { move(to: sheet.full) }
            case .restore: position.scrollTo(y: destination)
            }
        }
        .task(id: model.generation) {
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            bloomed = model.generation
        }
        .onChange(of: model.generation) {
            // New results are read from their top.
            lastPlace = nil
            router.searchPage?.place = nil
            if case .restore = wanted { wanted = nil }
            if scroll.offset > fullOffset + 1 { position.scrollTo(y: fullOffset) }
        }
        // Once for a search, not again when a better one replaces its photos.
        .onChange(of: model.reports) {
            let count = photos.count
            AccessibilityNotification.Announcement(count == 0 ? "No matches" : "\(count) photos").post()
        }
        .onChange(of: hasSheet) {
            guard !hasSheet else { return }
            lastPlace = nil
            router.searchPage?.place = nil
            wanted = nil
            position.scrollTo(y: 0)
        }
    }

    private var measuredHeader: some View {
        header
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                sheet.header = $0
            }
    }

    private var sheetPage: some View {
        VStack(spacing: 0) {
            measuredHeader
            scanningResults
        }
        .opacity(opacity)
        .safeAreaInset(edge: .bottom) { bar }
    }

    private var widePage: some View {
        let layout = layout
        let width = layout.panel?.minX ?? sheet.width
        return GeometryReader { viewport in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    measuredHeader
                    ScrollView {
                        VStack(spacing: 0) {
                            if sheet.isMeasured {
                                SearchStartView(
                                    model: model, size: layout.bubbles.size, isCompact: hasSheet, none: examples
                                )
                                .frame(width: layout.bubbles.width, height: layout.bubbles.height)
                                .transition(.opacity)
                                if !hasSheet {
                                    SearchKeptRow(regular: true) { model.open($0) }.padding(.top, 8)
                                }
                            }
                        }
                        .frame(width: width)
                        .padding(.bottom, barHeight + 8)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .scrollDisabled(hasSheet)
                    // A selected bubble's glow may reach over the edge.
                    .scrollClipDisabled(hasSheet)
                }
                .frame(width: width, height: sheet.page, alignment: .top)
                if let panel = layout.panel {
                    SearchPanel(model: model) { scanningResults }
                        .frame(width: panel.width, height: panel.height)
                        .offset(x: panel.minX, y: panel.minY)
                        .transition(reduceMotion ? .opacity : .offset(x: panel.width + 16))
                }
            }
            .frame(width: sheet.width, height: sheet.page, alignment: .topLeading)
            .overlay(alignment: .bottomLeading) {
                bar.frame(width: layout.field.width)
                    .padding(.leading, layout.field.minX)
                    .padding(.bottom, max(0, sheet.page - viewport.size.height))
            }
            .onChange(of: viewport.size.height, initial: true) { visibleHeight = viewport.size.height }
        }
        .animation(reduceMotion ? Motion.fade : .spring(duration: 0.45), value: hasSheet)
    }

    private var scanningResults: some View {
        ZStack(alignment: .top) {
            scrollView
            if model.isSearching || (model.isListening && photos.isEmpty) {
                ScanSweep().allowsHitTesting(false)
            }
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
        rememberPlace()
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
        rememberPlace()
        router.searchPath.append(route)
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
            .modifier(SearchSheetActions(isOn: hasSheet && !beside, isFull: showsFull, move: move, full: sheet.full))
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
        let full = hasSheet ? fullOffset : 0
        return ScrollView {
            Group {
                if beside {
                    VStack(spacing: 0) {
                        shapeHeader
                        photoResults
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16 + keyboard)
                } else {
                    sheetContent
                }
            }
        }
        .scrollIndicators(.hidden)
        // A selected bubble's glow may reach over the edge, as long as nothing has been scrolled past it.
        .scrollClipDisabled(!beside && isAtTop)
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
            if !beside, before != .animating, hasSheet, scroll.offset > 1, scroll.offset < sheet.full - 16,
                reach >= sheet.full - 1
            {
                move(to: scroll.offset > sheet.full / 2 ? sheet.full : 0)
            }
            rememberPlace()
        }
    }

    private var sheetContent: some View {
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

    private var bubbles: some View {
        let height = layout.bubbles.height
        let full = sheet.full
        let hasSheet = hasSheet
        return SearchStartView(
            model: model, size: layout.bubbles.size, isCompact: hasSheet,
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
        let full = sheet.full
        let shapeHeight = shapeHeight
        return VStack(spacing: 0) {
            shape
            photoResults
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

    private var photoResults: some View {
        SearchPhotos(
            model: model, photos: photos, layout: gridLayout, bloomed: bloomed, scroll: scroll,
            position: $position, gridFrame: $gridFrame, like: like, open: open)
    }

    private var shapeHeader: some View {
        SearchShapeHeader(
            model: model, width: gridWidth, height: beside ? 226 : regular ? 300 : 252, push: push,
            edit: { focused.wrappedValue = true }
        )
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            shapeHeight = $0
        }
        .motionRests((!beside && !showsFull) || !router.searchPath.isEmpty || router.searchViewer != nil)
    }

    private var shape: some View {
        let full = sheet.full
        return
            shapeHeader
            .visualEffect { content, proxy in
                content.opacity(1 - min(max(proxy.frame(in: .scrollView).minY / full, 0), 1))
            }
            .allowsHitTesting(showsFull)
            .accessibilityHidden(!showsFull)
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
            let chips = fieldChips
            if showsFull || !chips.isEmpty {
                SearchSelectionChips(model: model, selections: chips, showsKeep: !beside) { model.remove($0) }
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
        .frame(maxWidth: beside ? layout.field.width : regular ? 560 : nil)
        .padding(.horizontal, beside ? 0 : 14)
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

import SwiftUI

/// 5.3 Search — "Ranked by meaning, not file names".
struct SearchView: View {
    var seed: String?
    var embedded = false

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var model: SearchModel?
    @FocusState private var fieldFocused: Bool
    /// Width of the iPhone page, for the size of its tiles.
    @State private var pageWidth: CGFloat = 0
    /// The results (`SearchModel.generation`) that have finished blooming on iPhone, or were scrolled before that.
    @State private var bloomed = 0
    /// How far the page was scrolled when it was left, if it comes back. The keyboard then stays away.
    @State private var openingOffset: CGFloat?
    /// How far the iPhone page is scrolled.
    @State private var position = ScrollPosition()
    /// The page as it was, when it comes back after a spell was opened from one of its photos.
    private let kept: SearchPage?
    @State private var prefetcher = PrefetchScheduler()
    @Environment(\.zoomNamespace) private var zoomNS
    /// The iPhone page without the keyboard, and its header and search bar: what is left is for the bubbles.
    @State private var pageHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 54

    init(seed: String?, embedded: Bool = false, kept: SearchPage? = nil) {
        self.seed = seed
        self.embedded = embedded
        self.kept = kept
        _model = State(initialValue: kept?.model)
        _pageWidth = State(initialValue: kept?.width ?? 0)
        _bloomed = State(initialValue: kept?.model.generation ?? 0)
        _openingOffset = State(initialValue: kept?.offset)
    }

    var body: some View {
        Group {
            if let model { content(model) } else { Color.clear }
        }
        .background(AmbientBackground())
        .background {
            // Search covers the page that opened it, so the system has nothing to swipe back to.
            if !embedded && !isPad { TileSwipeBack { dismiss() }.accessibilityHidden(true) }
        }
        // After the background, which rests with the rest while the results scroll.
        .modifier(HomeScrollActivity())
        .task {
            if model == nil {
                let m = SearchModel(session: session)
                if let seed { m.type(seed) }
                model = m
                if !embedded { router.searchPage = SearchPage(model: m) }
            }
            #if DEBUG
                // Simulator testing: -debugSearchFocus YES taps the field.
                if UserDefaults.standard.bool(forKey: "debugSearchFocus") { fieldFocused = true }
            #endif
            await session.search.loadSuggestions()
            await session.people.ensureLoaded()
        }
    }

    private var isPad: Bool { hSize == .regular }

    /// iPhone's Search, which starts with bubbles. iPad keeps the Search it has.
    private var hasStartPage: Bool { !isPad && !embedded }

    private func showsBubbles(_ model: SearchModel) -> Bool { hasStartPage && !model.isTyped }

    /// The bubbles' space. A strip stays free below them.
    private var bubbleSize: CGSize {
        CGSize(width: max(0, pageWidth - 16), height: max(340, pageHeight - headerHeight - barHeight - 100))
    }

    @ViewBuilder
    private func content(_ model: SearchModel) -> some View {
        if isPad {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    header(model)
                    Spacer()
                    SearchBar(model: model, focused: $fieldFocused).frame(maxWidth: 520)
                }
                .padding(.horizontal, 24).padding(.top, 16)
                chipsRow(model).padding(.horizontal, 24)
                HStack(alignment: .top, spacing: 24) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if model.hasQuery, let best = visible(model).first {
                                bestMatch(best, model)
                            } else {
                                emptyState(model)
                            }
                            inThese(model)
                        }
                        .padding(.bottom, 40)
                    }
                    .frame(width: 360)
                    GeometryReader { g in
                        ScrollView { resultsGrid(model, columns: 4, width: g.size.width) }
                    }
                }
                .padding(.horizontal, 24)
                .overlay(alignment: .top) { if model.isSearching { ScanSweep() } }
            }
        } else {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(model).padding(.top, 8)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                headerHeight = $0
                            }
                        if showsBubbles(model), pageWidth > 0, pageHeight > 0 {
                            SearchStartView(model: model, size: bubbleSize) { tryExamples(model) }
                                .padding(.horizontal, -8)
                        }
                        if model.hasQuery {
                            if let e = model.error {
                                HStack {
                                    Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(
                                        Color(hex: 0xFFB4A8))
                                    Spacer()
                                    Button("Retry") { model.submit() }.buttonStyle(GlassPillStyle())
                                }
                            }
                            if let best = visible(model).first { bestMatch(best, model) }
                            inThese(model)
                            // Scrolled by the page itself: a scroll view of its own would build every tile at once.
                            VStack { resultsGrid(model, columns: 3, width: pageWidth - 32) }
                            if model.searchedOnce && visible(model).isEmpty && !model.isSearching {
                                Text("No matches. Try other words or another mode.").font(.callout).foregroundStyle(
                                    Tokens.textSecondary
                                ).padding(.top, 30)
                            }
                        } else if !hasStartPage {
                            emptyState(model)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollPosition($position)
                .onScrollPhaseChange { before, phase, context in
                    // Tiles that come up under the finger are there at once.
                    if phase == .interacting, bloomed != model.generation { bloomed = model.generation }
                    guard before != phase, phase == .idle, !embedded else { return }
                    router.searchPage?.offset = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                }
                .onAppear { if let openingOffset { position.scrollTo(y: openingOffset) } }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: { width in
                    pageWidth = width
                    if !embedded { router.searchPage?.width = width }
                }
                .task(id: model.generation) {
                    do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                    bloomed = model.generation
                }
                if model.isSearching { ScanSweep().allowsHitTesting(false) }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if hasStartPage, fieldFocused, model.text.isEmpty, !session.search.recents.isEmpty {
                        SearchRecents(recents: session.search.recents) {
                            search($0, with: model)
                        } clear: {
                            session.search.clearRecents()
                        }
                    }
                    // Above the bubbles, their rings say what is selected.
                    if !showsBubbles(model) { chipsRow(model) }
                    SearchBar(model: model, focused: $fieldFocused, isStart: hasStartPage)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            barHeight = $0
                        }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }
            .background {
                GeometryReader { g in
                    Color.clear.onChange(of: g.size.height, initial: true) { pageHeight = g.size.height }
                }
                .ignoresSafeArea(.keyboard)
            }
            .onChange(of: fieldFocused) { if fieldFocused { model.startEditing() } }
            .onChange(of: model.generation) {
                guard hasStartPage else { return }
                let count = visible(model).count
                AccessibilityNotification.Announcement(count == 0 ? "No matches" : "\(count) photos").post()
            }
        }
    }

    private func search(_ words: String, with model: SearchModel) {
        model.type(words)
        model.submit()
    }

    private func header(_ model: SearchModel) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Search").titleStyle(58)
                Text(
                    showsBubbles(model)
                        ? "Tap what you remember"
                        : model.mode == .smart
                            ? "Ranked by meaning, not file names" : "Searching \(model.mode.title.lowercased())"
                )
                .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
            }
            Spacer()
            if !embedded && !isPad {
                GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func visible(_ model: SearchModel) -> [Asset] {
        model.results.filter { !session.actions.removedIDs.contains($0.id) }
    }

    // MARK: Chips

    @ViewBuilder private func chipsRow(_ model: SearchModel) -> some View {
        if !model.chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.chips) { c in
                        Button {
                            model.removeChip(c)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: c.icon).font(.caption.weight(.bold))
                                Text(c.label).font(.label)
                                Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).opacity(0.7)
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .background(Capsule().fill(session.ambient.accent))
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .transition(
                            .scale(scale: 0.4, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 16))
                        )
                        .accessibilityLabel("\(c.label) filter")
                        .accessibilityHint("Removes this filter")
                    }
                }
            }
        }
    }

    // MARK: Results

    private func bestMatch(_ a: Asset, _ model: SearchModel) -> some View {
        Button {
            openViewer(a, model)
        } label: {
            ZStack(alignment: .bottomLeading) {
                AssetImage(id: a.id, thumbhash: a.thumbhash, size: .preview)
                    .frame(height: isPad ? 300 : 260)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous))
                    .zoomSource(a.id, zoomNS)
                VStack(alignment: .leading, spacing: 6) {
                    Text("BEST MATCH").font(.caption2.weight(.heavy)).tracking(1.8).foregroundStyle(
                        .white.opacity(0.85))
                    PhotoChip {
                        Text(LocalClock.string(a.localDate, .dayMonthYear))
                        if let c = a.city { Text("·"); Text(c) }
                    }
                }
                .padding(14)
            }
            .sheen()
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous).strokeBorder(
                    Tokens.glassStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .id("best-\(model.generation)")
        .bloom()
        .accessibilityLabel("Best match, \(a.accessibilityLabel)")
    }

    @ViewBuilder private func inThese(_ model: SearchModel) -> some View {
        if !model.faces.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("In these").capsLabel()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(model.faces, id: \.id) { f in
                            Button {
                                model.addPerson(f.name)
                            } label: {
                                VStack(spacing: 6) {
                                    PersonAvatar(personId: f.id, size: 54)
                                        .overlay(Circle().strokeBorder(Tokens.glassStroke, lineWidth: 1))
                                    Text(f.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                }
                                .frame(width: 66)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(
                                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                                    Haptics.tap()
                                    router.openPeople(f.id)
                                }
                            )
                            .accessibilityAction(named: "\(f.name) over time") { router.openPeople(f.id) }
                            .accessibilityLabel("\(f.name), in \(f.count) results")
                            .accessibilityHint("Adds \(f.name) to the search")
                        }
                    }
                }
            }
        }
    }

    /// Every result but the best match, for a scroll view that is `width` wide.
    @ViewBuilder private func resultsGrid(_ model: SearchModel, columns: Int, width: CGFloat) -> some View {
        let spacing: CGFloat = 6
        let tile = max(0, floor((width - spacing * CGFloat(columns - 1)) / CGFloat(columns)))
        let items = Array(visible(model).dropFirst())
        // On iPhone the tiles that come up while scrolling are simply there.
        let blooms = isPad || bloomed != model.generation
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: columns), spacing: spacing)
        {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                let isLast = i == items.count - 1
                AssetTile(asset: a, size: tile, radius: 16, hoverEnabled: isPad)
                    .bloom(delay: Motion.stagger(i % 24, step: 0.04), isOn: blooms)
                    .onTapGesture { openViewer(a, model) }
                    .onAppear {
                        if isLast { model.loadMore() }
                        warmThumbnails(around: i / columns, columns: columns, of: items)
                    }
                    // It became the last one on screen: the one after it was deleted.
                    .onChange(of: isLast) { if isLast { model.loadMore() } }
            }
        }
        .frame(maxWidth: .infinity)
        .id(model.generation)
        if model.canLoadMore { ProgressView().tint(.white).frame(maxWidth: .infinity).padding() }
    }

    /// Loads the thumbnails of the rows that come next, so they are there when the rows are.
    private func warmThumbnails(around row: Int, columns: Int, of items: [Asset]) {
        let pipeline = session.pipeline
        prefetcher.request(center: row) { center, forward in
            let ids = PrefetchWindow.ids(
                itemIDs: items.map(\.id), columns: columns, center: center, reach: 10, limit: 60, forward: forward,
                skip: { pipeline.cached($0, .thumbnail) != nil })
            pipeline.setThumbnailWindow(ids)
        }
    }

    private func openViewer(_ a: Asset, _ model: SearchModel) {
        session.search.remember(model.text)
        fieldFocused = false
        router.openViewer(a, in: visible(model))
    }

    // MARK: Empty state

    private func emptyState(_ model: SearchModel) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if !session.search.recents.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Recent").capsLabel()
                        Spacer()
                        Button("Clear") { session.search.clearRecents() }.font(.label).foregroundStyle(
                            Tokens.textSecondary
                        ).frame(minHeight: 44)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(Array(session.search.recents.enumerated()), id: \.element) { i, r in
                            Button {
                                model.text = r; model.submit()
                            } label: {
                                Chip(text: r, systemImage: "clock.arrow.circlepath")
                            }
                            .buttonStyle(.plain).rise(delay: Motion.stagger(i, step: 0.04))
                        }
                    }
                }
            }
            tryExamples(model)
        }
        .padding(.top, 8)
    }

    private func tryExamples(_ model: SearchModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try").capsLabel()
            FlowLayout(spacing: 8) {
                ForEach(Array(examples.enumerated()), id: \.element) { i, r in
                    Button {
                        search(r, with: model)
                    } label: {
                        Chip(text: r, systemImage: "sparkles")
                    }
                    .buttonStyle(.plain).rise(delay: 0.1 + Motion.stagger(i, step: 0.04))
                }
            }
        }
    }

    private var examples: [String] {
        var out = SearchStore.examples
        if let p = session.people.named.first { out.insert("\(p.name) last summer", at: 0) }
        if let c = session.library.cityCounts.first?.city ?? session.search.cities.first {
            out.insert("\(c) at night", at: 1)
        }
        return out
    }
}

/// Bottom search bar with the mode button.
struct SearchBar: View {
    @Bindable var model: SearchModel
    var focused: FocusState<Bool>.Binding
    /// iPhone's: the mode button stays away until it says something.
    var isStart = false

    private var showsMode: Bool { !isStart || focused.wrappedValue || model.mode != .smart }

    var body: some View {
        HStack(spacing: 8) {
            if showsMode {
                modeMenu
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.leading, 12)
                    .accessibilityHidden(true)
            }
            TextField("", text: Binding(get: { model.text }, set: { model.type($0) }))
                .focused(focused)
                .submitLabel(.search)
                .onSubmit { model.submit() }
                .autocorrectionDisabled()
                .foregroundStyle(.white)
                .accessibilityLabel("Search")
                .frame(minHeight: Tokens.tapTarget)
                .overlay(alignment: .leading) {
                    if model.text.isEmpty {
                        SearchPlaceholder(mode: model.mode, smartHint: isStart ? "Or say it your way" : nil)
                    }
                }
            if !model.text.isEmpty {
                Button {
                    model.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)).frame(
                        width: 44, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 6).padding(.trailing, 4)
        .frame(minHeight: 54)
        .liquidGlass(in: Capsule(), interactive: false)
    }

    private var modeMenu: some View {
        Menu {
            Picker("Mode", selection: $model.mode) {
                ForEach(SearchMode.allCases) { m in Label(m.title, systemImage: m.icon).tag(m) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.mode.icon).font(.system(size: 15, weight: .bold))
                Text(model.mode.title).font(.footnote.weight(.bold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).frame(minHeight: 40)
            .glassCapsule(fill: 0.14)
        }
        .accessibilityLabel("Search mode, \(model.mode.title)")
    }
}

/// Placeholder for the empty search field. In Smart mode it cycles through example
/// searches (a new one slides up every few seconds; still under Reduce Motion);
/// other modes show their fixed hint.
private struct SearchPlaceholder: View {
    let mode: SearchMode
    /// A hint that stands still, in place of the examples of Smart mode.
    var smartHint: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0

    var body: some View {
        let text = mode == .smart ? smartHint ?? SearchStore.examples[index % SearchStore.examples.count] : mode.prompt
        Text(text)
            .lineLimit(1)
            .foregroundStyle(.white.opacity(0.5))
            .id(text)
            .transition(
                .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity))
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: mode) {
                guard mode == .smart, smartHint == nil, !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(3.2))
                    withAnimation(Motion.spring) { index += 1 }
                }
            }
    }
}

/// Light sweep while a request is in flight.
struct ScanSweep: View {
    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(paused: reduceMotion)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                LinearGradient(
                    colors: [.clear, ambient.accent.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom
                )
                .frame(height: 140)
                .offset(y: -140 + (g.size.height + 140) * t)
                .blendMode(.plusLighter)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Wrapping row layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            maxX = max(maxX, x)
        }
        return CGSize(width: min(width, maxX), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

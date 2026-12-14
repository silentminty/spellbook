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
    @State private var localViewer: ViewerRequest?
    @FocusState private var fieldFocused: Bool
    @Environment(\.zoomNamespace) private var zoomNS

    var body: some View {
        Group {
            if let model { content(model) } else { Color.clear }
        }
        .background(AmbientBackground())
        .fullScreenCover(item: $localViewer) { req in
            ViewerView(request: req, session: session)
                .environment(router)
                .environment(session)
                .environment(session.ambient)
                .modifier(ZoomIfPossible(id: req.assets[safe: req.index]?.id, ns: zoomNS))
        }
        .task {
            if model == nil {
                let m = SearchModel(session: session)
                if let seed { m.text = seed }
                model = m
            }
            await session.search.loadSuggestions()
            await session.people.ensureLoaded()
        }
    }

    private var isPad: Bool { hSize == .regular }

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
                            if model.hasQuery, let best = visible(model).first { bestMatch(best, model) } else { emptyState(model) }
                            inThese(model)
                        }
                        .padding(.bottom, 40)
                    }
                    .frame(width: 360)
                    resultsGrid(model, columns: 4, skipFirst: true)
                }
                .padding(.horizontal, 24)
                .overlay(alignment: .top) { if model.isSearching { ScanSweep() } }
            }
        } else {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(model).padding(.top, 8)
                        if model.hasQuery {
                            if let e = model.error {
                                HStack {
                                    Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color(hex: 0xFFB4A8))
                                    Spacer()
                                    Button("Retry") { model.submit() }.buttonStyle(GlassPillStyle())
                                }
                            }
                            if let best = visible(model).first { bestMatch(best, model) }
                            inThese(model)
                            resultsGrid(model, columns: 3, skipFirst: true)
                            if model.searchedOnce && visible(model).isEmpty && !model.isSearching {
                                Text("No matches. Try other words or another mode.").font(.callout).foregroundStyle(Tokens.textSecondary).padding(.top, 30)
                            }
                        } else {
                            emptyState(model)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                if model.isSearching { ScanSweep().allowsHitTesting(false) }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    chipsRow(model)
                    SearchBar(model: model, focused: $fieldFocused)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }
            .onAppear { if !embedded { fieldFocused = true } }
        }
    }

    private func header(_ model: SearchModel) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Search").titleStyle(40)
                Text(model.mode == .smart ? "Ranked by meaning, not file names" : "Searching \(model.mode.title.lowercased())")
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
                        Button { model.removeChip(c) } label: {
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
                        .transition(.scale(scale: 0.4, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 16)))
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
                    Text("BEST MATCH").font(.caption2.weight(.heavy)).tracking(1.8).foregroundStyle(.white.opacity(0.85))
                    PhotoChip {
                        Text(LocalClock.string(a.localDate, .dayMonthYear))
                        if let c = a.city { Text("·"); Text(c) }
                    }
                }
                .padding(14)
            }
            .sheen()
            .overlay(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous).strokeBorder(Tokens.glassStroke, lineWidth: 1))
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
                            Button { model.addPerson(f.name) } label: {
                                VStack(spacing: 6) {
                                    PersonAvatar(personId: f.id, size: 54)
                                        .overlay(Circle().strokeBorder(Tokens.glassStroke, lineWidth: 1))
                                    Text(f.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                }
                                .frame(width: 66)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                                Haptics.tap()
                                router.openPeople(f.id)
                            })
                            .accessibilityAction(named: "\(f.name) over time") { router.openPeople(f.id) }
                            .accessibilityLabel("\(f.name), in \(f.count) results")
                            .accessibilityHint("Adds \(f.name) to the search")
                        }
                    }
                }
            }
        }
    }

    private func resultsGrid(_ model: SearchModel, columns: Int, skipFirst: Bool) -> some View {
        GeometryReader { g in
            let spacing: CGFloat = 6
            let tile = floor((g.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
            let items = Array(visible(model).dropFirst(skipFirst ? 1 : 0))
            ScrollView(isPad ? .vertical : []) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: columns), spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                        AssetTile(asset: a, size: tile, radius: 16)
                            .bloom(delay: Motion.stagger(i % 24, step: 0.04))
                            .onTapGesture { openViewer(a, model) }
                            .onAppear { if i >= items.count - 6 { model.loadMore() } }
                    }
                }
                .id(model.generation)
                if model.canLoadMore { ProgressView().tint(.white).frame(maxWidth: .infinity).padding() }
            }
        }
        .frame(minHeight: isPad ? nil : gridHeight(model, columns: columns))
    }

    private func gridHeight(_ model: SearchModel, columns: Int) -> CGFloat {
        let n = max(0, visible(model).count - 1)
        let rows = CGFloat((n + columns - 1) / columns)
        let tile = (UIScreen.main.bounds.width - 32 - 12) / CGFloat(columns)
        return rows * (tile + 6) + (model.canLoadMore ? 60 : 0)
    }

    private func openViewer(_ a: Asset, _ model: SearchModel) {
        session.search.remember(model.text)
        let list = visible(model)
        if embedded {
            router.openViewer(a, in: list)
        } else if let i = list.firstIndex(where: { $0.id == a.id }) {
            localViewer = ViewerRequest(assets: list, index: i)
        }
    }

    // MARK: Empty state

    private func emptyState(_ model: SearchModel) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if !session.search.recents.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Recent").capsLabel()
                        Spacer()
                        Button("Clear") { session.search.clearRecents() }.font(.label).foregroundStyle(Tokens.textSecondary).frame(minHeight: 44)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(Array(session.search.recents.enumerated()), id: \.element) { i, r in
                            Button { model.text = r; model.submit() } label: { Chip(text: r, systemImage: "clock.arrow.circlepath") }
                                .buttonStyle(.plain).rise(delay: Motion.stagger(i, step: 0.04))
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Try").capsLabel()
                FlowLayout(spacing: 8) {
                    ForEach(Array(examples.enumerated()), id: \.element) { i, r in
                        Button { model.text = r; model.submit() } label: { Chip(text: r, systemImage: "sparkles") }
                            .buttonStyle(.plain).rise(delay: 0.1 + Motion.stagger(i, step: 0.04))
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var examples: [String] {
        var out = SearchStore.examples
        if let p = session.people.named.first { out.insert("\(p.name) last summer", at: 0) }
        if let c = session.library.cityCounts.first?.city ?? session.search.cities.first { out.insert("\(c) at night", at: 1) }
        return out
    }
}

/// Bottom search bar with the mode button.
struct SearchBar: View {
    @Bindable var model: SearchModel
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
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
            TextField("", text: $model.text)
                .focused(focused)
                .submitLabel(.search)
                .onSubmit { model.submit() }
                .autocorrectionDisabled()
                .foregroundStyle(.white)
                .accessibilityLabel("Search")
                .overlay(alignment: .leading) {
                    if model.text.isEmpty {
                        SearchPlaceholder(mode: model.mode)
                    }
                }
            if !model.text.isEmpty {
                Button { model.text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 6).padding(.trailing, 4)
        .frame(minHeight: 54)
        .liquidGlass(in: Capsule(), interactive: false)
    }
}

/// Placeholder for the empty search field. In Smart mode it cycles through example
/// searches (a new one slides up every few seconds; still under Reduce Motion);
/// other modes show their fixed hint.
private struct SearchPlaceholder: View {
    let mode: SearchMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0

    var body: some View {
        let text = mode == .smart ? SearchStore.examples[index % SearchStore.examples.count] : mode.prompt
        Text(text)
            .lineLimit(1)
            .foregroundStyle(.white.opacity(0.5))
            .id(text)
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: mode) {
                guard mode == .smart, !reduceMotion else { return }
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
                LinearGradient(colors: [.clear, ambient.accent.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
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

struct ZoomIfPossible: ViewModifier {
    let id: String?
    let ns: Namespace.ID?
    func body(content: Content) -> some View {
        if let id, let ns { content.navigationTransition(.zoom(sourceID: id, in: ns)) } else { content }
    }
}

import SwiftUI

/// 5.3 Search — "Ranked by meaning, not file names".
struct SearchView: View {
    var seed: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var model: SearchModel?
    @FocusState private var fieldFocused: Bool
    /// The page as it was, when it comes back after a spell was opened from one of its photos.
    private let kept: SearchPage?

    init(seed: String?, kept: SearchPage? = nil) {
        self.seed = seed
        self.kept = kept
        _model = State(initialValue: kept?.model)
    }

    var body: some View {
        Group {
            if let model { content(model) } else { Color.clear }
        }
        .environment(\.searchHovers, session.search.amount == .pad && !reduceMotion)
        .background(AmbientBackground())
        .background {
            if inSearchStack, session.search.amount == .pad, router.showSearch,
                router.searchPath.isEmpty, router.isPhotoPageClosed
            {
                Button("Focus search") { fieldFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .background {
            // Search covers the page that opened it, so the system has nothing to swipe back to.
            TileSwipeBack { dismiss() }.accessibilityHidden(true)
        }
        // After the background, which rests with the rest while the results scroll.
        .modifier(HomeScrollActivity())
        .task {
            if model == nil {
                let m = SearchModel(session: session)
                if let seed { m.type(seed) }
                model = m
                router.searchPage = SearchPage(model: m)
            }
            #if DEBUG
                // Simulator testing: -debugSearchFocus YES taps the field.
                if UserDefaults.standard.bool(forKey: "debugSearchFocus") { fieldFocused = true }
            #endif
            await session.search.loadSuggestions()
            await session.people.ensureLoaded()
        }
    }

    private func content(_ model: SearchModel) -> some View {
        SearchSheetPage(
            model: model, focused: $fieldFocused, kept: kept, openViewer: { openViewer($0, model) },
            close: { dismiss() }, examples: { tryExamples(model) })
    }

    private func search(_ words: String, with model: SearchModel) {
        model.type(words)
        model.submit()
    }

    private func openViewer(_ a: Asset, _ model: SearchModel) {
        session.search.remember(model.text)
        fieldFocused = false
        router.openViewer(a, in: model.shownResults.filter { !session.actions.removedIDs.contains($0.id) })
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

extension EnvironmentValues {
    @Entry var searchHovers = false
}

/// Bottom search bar with the mode button.
struct SearchBar: View {
    @Bindable var model: SearchModel
    var focused: FocusState<Bool>.Binding
    private var showsMode: Bool { focused.wrappedValue || model.mode != .smart }

    /// The words with the recognized ones in their colors. Only while the field isn't being edited: the
    /// field itself can't color words, and words laid over it would not move with its cursor and scrolling.
    private var colored: AttributedString? {
        guard !focused.wrappedValue, model.mode == .smart else { return nil }
        let words = model.spoken
        guard words.contains(where: { $0.kind?.color != nil }) else { return nil }
        return AttributedString(words, plain: .body, recognized: .body.weight(.bold))
    }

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
            let colored = colored
            TextField("", text: Binding(get: { model.text }, set: { model.type($0) }))
                .focused(focused)
                .submitLabel(.search)
                .onSubmit { model.submit() }
                .autocorrectionDisabled()
                .foregroundStyle(colored == nil ? .white : .clear)
                .accessibilityLabel("Search")
                .frame(minHeight: Tokens.tapTarget)
                .overlay(alignment: .leading) {
                    if let colored {
                        Text(colored).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    if model.text.isEmpty {
                        Text(model.mode == .smart ? "Or say it your way" : model.mode.prompt)
                            .lineLimit(1).foregroundStyle(.white.opacity(0.5)).allowsHitTesting(false)
                            .accessibilityHidden(true)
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

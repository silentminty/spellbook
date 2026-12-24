import SwiftUI

/// What the deck derives from the whole library. Built off the main thread whenever
/// the library index changes, so scrolling Home never recomputes it.
nonisolated struct SpellDeckData: Sendable {
    var availability: [SpellID: SpellAvailability] = [:]
    var yearsAgo: [Spells.YearGroup] = []
    /// This year's Palette: the month chips' colors and the year's numbers.
    var palette: SpellPalette?
    /// Every Live Photo, newest first, for the Live portraits card and its daily selection.
    var liveAssets: [Asset] = []
    var trip: SavedTrip?
    /// The last trip's located assets, oldest first.
    var tripAssets: [Asset] = []
    var tripPhotos: [Asset] = []
    /// The last trip day by day, for the pop-up map.
    var tripStory: TripStory.Saved?
    var suggestionCount = 0
    var tripScene: TripScene?

    /// `tripAssets` are the assets of `trip` (looked up by the caller, which has the library index).
    static func build(assets: [Asset], namedPeopleCount: Int, trip: SavedTrip?, tripAssets: [Asset], tripStory: TripStory.Saved? = nil, today: Date) -> SpellDeckData {
        var d = SpellDeckData()
        d.availability = Spells.availability(assets: assets, namedPeopleCount: namedPeopleCount, today: today)
        d.liveAssets = Spells.livePortraits(assets, limit: .max)
        d.trip = trip
        d.tripAssets = Spells.tripAssets(tripAssets)
        d.tripPhotos = Spells.tripPhotos(d.tripAssets)
        d.tripStory = tripStory
        d.tripScene = tripStory.map(TripScene.whole)
        d.yearsAgo = Spells.yearsAgoToday(assets, today: today)
        d.palette = SpellPalette.build(assets, year: LocalClock.year(today), today: today)
        return d
    }
}

/// "Spells": a section of small glass cards, each doing one thing with the library.
/// A spell shows only when the library has data for it; nothing shows while the library loads.
struct SpellDeckView: View {
    /// 2 packs the bento on two columns (iPhone); 4 on four (iPad).
    var columns = 2
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @State private var data: SpellDeckData?
    @State private var arranging = false
    @State private var arrangedSpellToCast: SpellID?
    /// The Book's turned-to page; nil until the reader turns one (then it is today's spell).
    @State private var bookPage: Int?
    @State private var arrangement = SpellPreferences().arrangement
    /// Bumped each time Home appears; animations that run once per appearance (Palette's fan-out) key off it.
    @State private var appearances = 0

    private struct Key: Equatable { let ready: Bool; let revision: Int; let dayKey: Int; let namedPeople: Int; let saved: [SavedTrip]; let removed: Set<String> }

    var body: some View {
        let availability = availability
        let visible = arrangement.visible { availability[$0]?.isAvailable == true }
        // With every available spell hidden the deck still needs its header, or "Hold to arrange" would be unreachable.
        let hasAvailable = availability.values.contains(where: \.isAvailable)
        let hasLockedSpell = [SpellID.livePortraits, .peopleOverTime, .lastTrip, .play, .passport, .impossibleDay].contains {
            availability[$0]?.isAvailable != true
        }
        VStack(alignment: .leading, spacing: 12) {
            if let data, !visible.isEmpty || hasAvailable {
                header(hint: hasLockedSpell, page: layoutHint(visible)).rise(delay: 0.05)
                // Only the saved layout is built; the other one's views don't stay alive.
                switch arrangement.layout {
                case .bento: bento(visible, data: data)
                case .sky: sky(visible, data: data)
                case .book: book(visible, data: data)
                case .reading: reading(visible)
                }
            }
        }
        .environment(\.castSpell, SpellCast { spell in
            if let data { SpellCaster.cast(spell, data: data, router: router) }
        })
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) { if data != nil { openArrange() } }
        .fullScreenCover(isPresented: $arranging, onDismiss: finishArrange) {
            SpellArrangeView(availability: availability, onCast: { spell in
                arrangedSpellToCast = spell
                arranging = false
            }, onDone: { arranging = false }, onChange: { session.sync?.changed() })
        }
        .onChange(of: app.syncPreferences.spellRevision, initial: true) {
            if !arranging { arrangement = SpellPreferences().arrangement }
        }
        .environment(\.homeAppearance, appearances)
        .onAppear { appearances += 1 }
        .animation(Motion.spring, value: visible)
        .task(id: Key(ready: session.library.state == .ready, revision: session.library.revision, dayKey: LocalClock.dayKey(Self.today()),
                      namedPeople: session.people.named.count, saved: session.trips.trips, removed: session.actions.removedIDs)) {
            guard session.library.state == .ready else { data = nil; return }
            let assets = session.library.assets
            let named = session.people.named.count
            let trip = session.trips.last
            let removed = session.actions.removedIDs
            let today = Self.today()
            let updated = await Task.detached {
                let visible = removed.isEmpty ? assets : assets.filter { !removed.contains($0.id) }
                let library = await TripSuggestions.prepare(visible)
                var story: TripStory.Saved?
                if let trip { story = await TripStory.build(trip, library: library) }
                let ground = story?.parts.flatMap(\.assets) ?? []
                var deck = SpellDeckData.build(assets: visible, namedPeopleCount: named, trip: trip, tripAssets: ground,
                                               tripStory: story, today: today)
                if trip == nil {
                    deck.suggestionCount = await TripSuggestions.suggestions(in: library).filter { $0.endDay <= LocalClock.dayKey(today) }.count
                }
                return deck
            }.value
            if !Task.isCancelled { data = updated }
        }
    }

    private var availability: [SpellID: SpellAvailability] {
        guard var availability = data?.availability else { return [:] }
        availability[.play] = session.echoes.spellAvailability
        // Hearts given or taken away in the app count at once; until the store has sorted the library, Home's own count stands.
        if let byHeart = session.byHeart.spellAvailability { availability[.silver] = byHeart }
        if let daydream = session.daydream.spellAvailability { availability[.impossibleDay] = daydream }
        if let atlas = session.atlas.spellAvailability { availability[.passport] = atlas }
        return availability
    }

    /// The bento: today's spell large, then wide tiles and pairs of small tiles (see `SpellBento`).
    @ViewBuilder private func bento(_ visible: [SpellID], data: SpellDeckData) -> some View {
        let hero = SpellBento.todaysSpell(visible: visible, today: Self.today())
        let rows = SpellBento.pack(visible: visible, hero: hero, columns: columns)
        VStack(spacing: Self.gap) {
            ForEach(Array(rows.enumerated()), id: \.element) { i, row in
                rowView(row, data: data)
                    .rise(delay: 0.1 + Motion.stagger(i, step: 0.08))
            }
        }
    }

    /// The sky: the same visible spells as stars (see `SpellSkyView`). Long press opens Arrange.
    @ViewBuilder private func sky(_ visible: [SpellID], data: SpellDeckData) -> some View {
        let today = Self.today()
        let hero = SpellBento.todaysSpell(visible: visible, today: today)
        SpellSkyView(visible: visible, hero: hero,
                     heroSubtitle: hero.map { SpellSubtitle.text(for: $0, data: data, today: today) } ?? "",
                     onArrange: openArrange)
            .rise(delay: 0.1)
    }

    /// The book: one spell per page, opened at today's spell (see `SpellBookView`).
    @ViewBuilder private func book(_ visible: [SpellID], data: SpellDeckData) -> some View {
        let today = Self.today()
        let hero = SpellBento.todaysSpell(visible: visible, today: today)
        SpellBookView(visible: visible, hero: hero, page: $bookPage,
                      subtitle: { SpellSubtitle.text(for: $0, data: data, today: today) },
                      art: { card($0, size: .large, data: data, allowsFanSwipe: false) })
            .rise(delay: 0.1)
    }

    /// The reading: three cards drawn for today and the deck of the rest (see `SpellReadingView`).
    @ViewBuilder private func reading(_ visible: [SpellID]) -> some View {
        let today = Self.today()
        SpellReadingView(visible: visible, hero: SpellBento.todaysSpell(visible: visible, today: today), today: today)
            .rise(delay: 0.1)
    }

    /// The line beside the header title: "Page N of M" in the Book, "Today's reading" in the Reading.
    private func layoutHint(_ visible: [SpellID]) -> String? {
        guard !visible.isEmpty else { return nil }
        switch arrangement.layout {
        case .book:
            let hero = SpellBento.todaysSpell(visible: visible, today: Self.today())
            return "Page \(SpellBookView<EmptyView>.current(page: bookPage, visible: visible, hero: hero) + 1) of \(visible.count)"
        case .reading: return "Today's reading"
        case .bento, .sky: return nil
        }
    }

    /// Natural height of a half-width unit (`wide` or `pair`) or full-width row.
    private static func naturalHeight(_ row: SpellBentoRow) -> CGFloat {
        switch row {
        case .large: SpellTileSize.large.height
        case .wide(let a): a.wideTileHeight ?? SpellTileSize.wide.height
        case .pair: SpellTileSize.small.height
        case .join(let a, let b): max(naturalHeight(a), naturalHeight(b))
        case .hero(_, let beside):
            beside.isEmpty ? SpellTileSize.large.height
                : max(SpellTileSize.large.height, beside.map(naturalHeight).reduce(0, +) + gap * CGFloat(beside.count - 1))
        }
    }

    /// Lays out one row. `height` overrides the tiles' natural height (used to line up neighbors).
    private func rowView(_ row: SpellBentoRow, data: SpellDeckData, height: CGFloat? = nil) -> AnyView {
        switch row {
        case .large(let a): return AnyView(card(a, size: .large, data: data).environment(\.spellTileHeight, height))
        case .wide(let a): return AnyView(card(a, size: .wide, data: data).environment(\.spellTileHeight, height ?? a.wideTileHeight))
        case .pair(let a, let b):
            return AnyView(SpellColumns(spacing: Self.gap) {
                card(a, size: .small, data: data)
                card(b, size: .small, data: data)
            }.environment(\.spellTileHeight, height))
        case .join(let a, let b):
            let h = Self.naturalHeight(row)
            return AnyView(SpellColumns(spacing: Self.gap) {
                rowView(a, data: data, height: h)
                rowView(b, data: data, height: h)
            })
        case .hero(let h, let beside):
            guard !beside.isEmpty else { return rowView(.large(h), data: data) }
            let total = Self.naturalHeight(row)
            // Spare height (a lone unit beside the hero) goes to the units so no gap is left.
            let spare = (total - beside.map(Self.naturalHeight).reduce(0, +) - Self.gap * CGFloat(beside.count - 1)) / CGFloat(beside.count)
            return AnyView(SpellColumns(spacing: Self.gap) {
                card(h, size: .large, data: data).environment(\.spellTileHeight, total)
                VStack(spacing: Self.gap) {
                    ForEach(Array(beside.enumerated()), id: \.offset) { _, unit in
                        rowView(unit, data: data, height: Self.naturalHeight(unit) + spare)
                    }
                }
            })
        }
    }

    /// Space between tiles, across and down.
    private static let gap: CGFloat = 12

    private func openArrange() {
        Haptics.tap()
        arranging = true
    }

    private func finishArrange() {
        arrangement = SpellPreferences().arrangement
        if let spell = arrangedSpellToCast, let data {
            SpellCaster.cast(spell, data: data, router: router)
        }
        arrangedSpellToCast = nil
    }

    /// `hint`: some spell has no data yet, so say more can appear.
    private func header(hint: Bool, page: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Spells").sectionTitleStyle()
                if let page {
                    // The Book's "Page N of M" or the Reading's title, on the title's baseline.
                    Text(page).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        .padding(.leading, 4)
                }
                Spacer()
                Button("Hold to arrange") { openArrange() }
                    .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    .frame(minHeight: Tokens.tapTarget)
                    .accessibilityHint("Opens a screen to reorder or hide spells")
            }
            if hint {
                Text("More appear as your library grows.").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    @ViewBuilder private func card(_ spell: SpellID, size: SpellTileSize, data: SpellDeckData, allowsFanSwipe: Bool = true) -> some View {
        switch spell {
        case .yearsAgoToday:
            YearsAgoTodayCard(size: size, groups: data.yearsAgo, today: Self.today(), allowsFanSwipe: allowsFanSwipe)
        case .colorOfYear: ColorOfYearCard(size: size, palette: data.palette, today: Self.today())
        case .livePortraits: LivePortraitsCard(size: size, photos: data.liveAssets)
        case .peopleOverTime: PeopleOverTimeCard(size: size)
        case .lastTrip: 
            if let trip = data.trip {
                LastTripCard(size: size, trip: trip, assets: data.tripAssets, photos: data.tripPhotos, story: data.tripStory, scene: data.tripScene,
                             today: Self.today())
            } else { EmptyTripCard(size: size, choices: data.suggestionCount) }
        case .spin: SpinCard(size: size, today: Self.today())
        case .play: EchoesCard(size: size, today: Self.today(), covered: arranging)
        case .silver: ByHeartSpellCard(size: size)
        case .passport: AtlasSpellCard(size: size, covered: arranging)
        case .impossibleDay:
            StandInSpellCard(spell: spell, size: size)
                .modifier(DaydreamVisibility(covered: arranging))
        case .wideWorld, .goldenHour, .whereItBegan: StandInSpellCard(spell: spell, size: size)
        }
    }

    /// Today's wall-clock date, read in the GMT calendar `LocalClock` uses.
    static func today() -> Date {
        LocalClock.local(fromUTC: Date(), offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600)
    }
}

extension SpellID {
    /// A wide Bento tile's own height, when it isn't the usual one. Live portraits is as tall as the large
    /// tile, so the photo behind its plate is big enough to see.
    var wideTileHeight: CGFloat? { self == .livePortraits ? SpellTileSize.large.height : nil }
}

/// Darkens the lower part of a photo that fills a tile, so the title on it stays readable.
struct SpellPhotoShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.78), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension SpellTileSize {
    /// Tile height in points.
    var height: CGFloat {
        switch self {
        case .large: 204
        case .wide: 104
        case .small: 160
        }
    }

    /// Corner radius in points.
    var radius: CGFloat { self == .large ? 28 : 24 }

    /// Today's spell is the only large tile; its VoiceOver label starts with this.
    var labelPrefix: String { self == .large ? "Today's spell, " : "" }

    /// Padding that keeps a tile's leading content clear of the "Today's spell" chip.
    var chipClearance: CGFloat { self == .large ? 30 : 0 }
}

/// The small "Today's spell" glass chip on the large tile.
private struct SpellHeroChip: ViewModifier {
    let size: SpellTileSize
    @Environment(\.spellShowsHeroChip) private var showsChip

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            if size == .large, showsChip {
                Text("Today's spell").font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 24)
                    .glassCapsule(fill: 0.14, stroke: 0.25)
                    .padding(.leading, 16).padding(.top, 14)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Adds the "Today's spell" chip when `size` is `.large`.
    func spellHeroChip(_ size: SpellTileSize) -> some View { modifier(SpellHeroChip(size: size)) }
}

private struct SpellTileHeightKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    /// Overrides a spell tile's height (the iPad bento stretches tiles to line up with their neighbors).
    var spellTileHeight: CGFloat? {
        get { self[SpellTileHeightKey.self] }
        set { self[SpellTileHeightKey.self] = newValue }
    }
}

/// Lays its subviews out in equal-width columns, as tall as the tallest.
private struct SpellColumns: Layout {
    var spacing: CGFloat

    private func columnWidth(_ total: CGFloat, count: Int) -> CGFloat {
        (total - spacing * CGFloat(count - 1)) / CGFloat(count)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let w = columnWidth(width, count: subviews.count)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = columnWidth(bounds.width, count: subviews.count)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (w + spacing), y: bounds.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: w, height: bounds.height))
        }
    }
}

/// The glass surface every spell card shares.
struct SpellCardShell<Content: View>: View {
    var size: SpellTileSize
    /// False for cards whose art covers the whole tile: the blur behind would never show but
    /// would still be redrawn every frame. Those get only the glass edge.
    var glass = true
    @Environment(\.spellTileHeight) private var heightOverride
    @Environment(\.spellBookArt) private var bookArt
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        Group {
            if bookArt {
                // A book page's art: the page is the surface, so no glass or edge.
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: heightOverride ?? size.height)
            } else if glass {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: heightOverride ?? size.height)
                    .glass(cornerRadius: size.radius, fill: 0.07, stroke: 0.16)
            } else {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: heightOverride ?? size.height)
                    .background(Tokens.solidGlass, in: shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            }
        }
            .spellHeroChip(size)
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .hoverEffect(.lift)
    }
}

/// Home knows the timeline before it knows which photos kept camera details.
/// Ask for the exact result only while this spell is visible.
private struct DaydreamVisibility: ViewModifier {
    let covered: Bool
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scene
    @State private var visible = false

    func body(content: Content) -> some View {
        let active = visible && !covered && scene == .active && router.section == .home
            && router.paths[.home, default: []].isEmpty && !router.showSearch && router.viewer == nil
            && session.library.hasFreshCompleteTimeline && session.cameraPhotos != nil
        content
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
            .task(id: active) {
                if active { await session.daydream.ensureToday() }
            }
    }
}

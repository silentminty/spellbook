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
    /// The last trip day by day, for the pop-up map.
    var tripStory: TripStory.Saved?
    var suggestionCount = 0
    var tripScene: TripScene?
    /// The newest photo of up to three years, for the Table's box of prints.
    var boxCovers: [Asset] = []

    /// `tripStory` is the last trip day by day (built by the caller, which has the library index).
    static func build(assets: [Asset], namedPeopleCount: Int, tripStory: TripStory.Saved? = nil, today: Date) -> SpellDeckData {
        var d = SpellDeckData()
        d.availability = Spells.availability(assets: assets, namedPeopleCount: namedPeopleCount, today: today)
        d.liveAssets = Spells.livePortraits(assets, limit: .max)
        d.tripStory = tripStory
        d.tripScene = tripStory.map(TripScene.whole)
        d.yearsAgo = Spells.yearsAgoToday(assets, today: today)
        d.palette = SpellPalette.build(assets, year: LocalClock.year(today), today: today)
        d.boxCovers = SpellTable.boxCovers(assets)
        return d
    }
}

/// "Spells": a section of small glass cards, each doing one thing with the library.
/// A spell shows only when the library has data for it; nothing shows while the library loads.
struct SpellDeckView: View {
    /// 2 packs the bento on two columns (iPhone); 4 on four (iPad).
    var columns = 2
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    /// Bumped each time Home appears; animations that run once per appearance (Palette's fan-out) key off it.
    @State private var appearances = 0

    private var arranging: Bool { deck.arranging }

    var body: some View {
        let data = deck.data
        let availability = deck.availability(session)
        let visible = deck.arrangement.visible { availability[$0]?.isAvailable == true }
        // With every available spell hidden the deck still needs its header, or "Hold to arrange" would be unreachable.
        let hasAvailable = availability.values.contains(where: \.isAvailable)
        let hasLockedSpell = [SpellID.livePortraits, .peopleOverTime, .lastTrip, .play, .passport, .impossibleDay, .wideWorld].contains {
            !SpellID.shelved.contains($0) && availability[$0]?.isAvailable != true
        }
        let rows = SpellBento.pack(visible: visible, sizes: deck.arrangement.sizes, columns: columns)
        VStack(alignment: .leading, spacing: 12) {
            if let data, !visible.isEmpty || hasAvailable {
                header(hint: hasLockedSpell).rise(delay: 0.05)
                bento(rows, data: data)
            }
        }
        .environment(\.castSpell, SpellCast { spell in
            if let data = deck.data { SpellCaster.cast(spell, data: data, router: router) }
        })
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) { if deck.data != nil { deck.openArrange() } }
        .environment(\.homeAppearance, appearances)
        .onAppear { appearances += 1 }
        .animation(Motion.spring, value: rows)
    }

    /// The bento: large, wide and pairs of small tiles (see `SpellBento`).
    private func bento(_ rows: [SpellBentoRow], data: SpellDeckData) -> some View {
        VStack(spacing: SpellBento.gap) {
            ForEach(Array(rows.enumerated()), id: \.element) { i, row in
                rowView(row, data: data)
                    .rise(delay: 0.1 + Motion.stagger(i, step: 0.08))
            }
        }
    }

    /// Lays out one row. `height` overrides the tiles' natural height (used to line up neighbors).
    private func rowView(_ row: SpellBentoRow, data: SpellDeckData, height: CGFloat? = nil) -> AnyView {
        switch row {
        case .large(let a): return AnyView(card(a, size: .large, data: data).environment(\.spellTileHeight, height))
        case .wide(let a): return AnyView(card(a, size: .wide, data: data).environment(\.spellTileHeight, height ?? a.wideTileHeight))
        case .pair(let a, let b):
            return AnyView(SpellColumns(spacing: SpellBento.gap) {
                card(a, size: .small, data: data)
                card(b, size: .small, data: data)
            }.environment(\.spellTileHeight, height))
        case .join(let a, let b):
            let h = SpellBento.naturalHeight(row)
            return AnyView(SpellColumns(spacing: SpellBento.gap) {
                rowView(a, data: data, height: h)
                rowView(b, data: data, height: h)
            })
        case .hero(let h, let beside):
            guard !beside.isEmpty else { return rowView(.large(h), data: data) }
            let total = SpellBento.naturalHeight(row)
            let heights = SpellBento.besideHeights(beside, in: total)
            return AnyView(SpellColumns(spacing: SpellBento.gap) {
                card(h, size: .large, data: data).environment(\.spellTileHeight, total)
                VStack(spacing: SpellBento.gap) {
                    ForEach(Array(zip(beside, heights).enumerated()), id: \.offset) { _, unit in
                        rowView(unit.0, data: data, height: unit.1)
                    }
                }
            })
        }
    }

    /// `hint`: some spell has no data yet, so say more can appear.
    private func header(hint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Spells").sectionTitleStyle()
                Spacer()
                Button("Hold to arrange") { deck.openArrange() }
                    .font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    .frame(minHeight: Tokens.tapTarget)
                    .accessibilityHint("Opens a screen to reorder or hide spells")
            }
            if hint {
                Text("More appear as your library grows.").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    @ViewBuilder private func card(_ spell: SpellID, size: SpellTileSize, data: SpellDeckData) -> some View {
        switch spell {
        case .yearsAgoToday:
            YearsAgoTodayCard(size: size, groups: data.yearsAgo, today: Self.today())
        case .colorOfYear: ColorOfYearCard(size: size, palette: data.palette, today: Self.today())
        case .livePortraits: LivePortraitsCard(size: size, photos: data.liveAssets)
        case .peopleOverTime: PeopleOverTimeCard(size: size)
        case .lastTrip:
            if let story = data.tripStory, let scene = data.tripScene {
                LastTripCard(size: size, story: story, scene: scene, today: Self.today())
            } else { EmptyTripCard(size: size, choices: data.suggestionCount) }
        case .spin: SpinCard(size: size, today: Self.today())
        case .play: EchoesCard(size: size, today: Self.today(), covered: arranging)
        case .silver: ByHeartSpellCard(size: size)
        case .passport: AtlasSpellCard(size: size, covered: arranging)
        case .impossibleDay:
            DaydreamCard(size: size, covered: arranging)
        case .wideWorld:
            WideWorldCard(size: size, covered: arranging)
        case .goldenHour, .whereItBegan: StandInSpellCard(spell: spell, size: size)
        }
    }

    /// Today's wall-clock date, read in the GMT calendar `LocalClock` uses.
    static func today() -> Date {
        LocalClock.local(fromUTC: Date(), offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600)
    }
}

/// Darkens the lower part of a photo that fills a tile, so the title on it stays readable.
struct SpellPhotoShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.78), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension SpellTileSize {
    /// Corner radius in points.
    var radius: CGFloat { self == .large ? 28 : 24 }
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
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        Group {
            if glass {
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
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .hoverEffect(.lift)
    }
}

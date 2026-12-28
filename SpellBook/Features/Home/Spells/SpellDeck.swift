import SwiftUI

/// What the deck derives from the whole library. Built off the main thread whenever
/// the library index changes, so scrolling Home never recomputes it.
nonisolated struct SpellDeckData: Sendable {
    var availability: [SpellID: SpellAvailability] = [:]
    var yearsAgo: [Spells.YearGroup] = []
    /// This year's Palette: the month chips' colors and the year's numbers.
    var palette: SpellPalette?
    /// Every Live Photo, newest first.
    var liveAssets: [Asset] = []
    /// Today's portrait among them, for the Live portraits tile and the Table's gilt frame.
    var portrait: Asset?
    /// The hearts given or taken in the app that `portrait` was picked with.
    var portraitFavorites: [String: Bool] = [:]
    /// The last trip day by day, for the pop-up map.
    var tripStory: TripStory.Saved?
    var suggestionCount = 0
    var tripScene: TripScene?
    /// The newest photo of up to three years, for the Table's box of prints.
    var boxCovers: [Asset] = []

    /// `tripStory` is the last trip day by day (built by the caller, which has the library index).
    static func build(
        assets: [Asset], namedPeopleCount: Int, tripStory: TripStory.Saved? = nil,
        favorites: [String: Bool] = [:], today: Date
    ) -> SpellDeckData {
        var d = SpellDeckData()
        d.availability = Spells.availability(assets: assets, namedPeopleCount: namedPeopleCount, today: today)
        d.liveAssets = Spells.livePortraits(assets, limit: .max)
        d.portrait = LivePortraits.todaysPortrait(liveAssets: d.liveAssets, favorites: favorites, today: today)
        d.portraitFavorites = favorites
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
    /// 2 packs the bento on two columns (iPhone); 4 on four (a large iPhone on its side).
    var columns = 2
    let deck: SpellDeck
    @Environment(Session.self) private var session

    var body: some View {
        let data = deck.data
        let availability = deck.availability(session)
        let visible = deck.arrangement.visible { availability[$0]?.isAvailable == true }
        // With every available spell hidden the deck still needs its Edit button.
        let hasAvailable = availability.values.contains(where: \.isAvailable)
        let hasLockedSpell = [
            SpellID.livePortraits, .peopleOverTime, .lastTrip, .play, .passport, .impossibleDay, .wideWorld,
        ].contains {
            !SpellID.shelved.contains($0) && availability[$0]?.isAvailable != true
        }
        let rows = SpellBento.pack(visible: visible, sizes: deck.arrangement.sizes, columns: columns)
        VStack(alignment: .leading, spacing: 12) {
            if let data, !visible.isEmpty || hasAvailable {
                header(hint: hasLockedSpell).rise(delay: 0.05)
                SpellBentoDeck(deck: deck, rows: rows, visible: visible, columns: columns) { spell, size in
                    Self.card(spell, size: size, data: data)
                }
                editButton.rise(delay: 0.1)
            }
        }
        .modifier(SpellCardEnvironment(deck: deck))
    }

    /// `hint`: some spell has no data yet, so say more can appear.
    private func header(hint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Spells").sectionTitleStyle().frame(minHeight: Tokens.tapTarget)
            if hint {
                Text("More appear as your library grows.").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    /// Under the last tile, as on the Table. The edit bar has Done.
    private var editButton: some View {
        Button("Edit") { deck.startEditing() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tokens.textSecondary)
            .padding(.horizontal, 20)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
            .accessibilityHint("Moves, resizes and hides spells")
            .opacity(deck.editing ? 0 : 1)
            .disabled(deck.editing)
            .accessibilityHidden(deck.editing)
            .frame(maxWidth: .infinity)
    }

    /// The card of `spell`, at `size`.
    @ViewBuilder static func card(_ spell: SpellID, size: SpellTileSize, data: SpellDeckData) -> some View {
        switch spell {
        case .yearsAgoToday:
            YearsAgoTodayCard(size: size, allGroups: data.yearsAgo, today: today())
        case .colorOfYear: ColorOfYearCard(size: size, palette: data.palette, today: today())
        case .livePortraits: LivePortraitsCard(size: size, portrait: data.portrait, count: data.liveAssets.count)
        case .peopleOverTime: PeopleOverTimeCard(size: size)
        case .lastTrip:
            if let story = data.tripStory, let scene = data.tripScene {
                LastTripCard(size: size, story: story, scene: scene, today: today())
            } else {
                EmptyTripCard(size: size, choices: data.suggestionCount)
            }
        case .spin: SpinCard(size: size, today: today())
        case .play: EchoesCard(size: size, today: today())
        case .silver: ByHeartSpellCard(size: size)
        case .passport: AtlasSpellCard(size: size)
        case .impossibleDay: DaydreamCard(size: size)
        case .wideWorld: WideWorldCard(size: size)
        case .goldenHour, .whereItBegan: StandInSpellCard(spell: spell, size: size)
        }
    }

    /// Today's wall-clock date, read in the GMT calendar `LocalClock` uses.
    static func today() -> Date {
        LocalClock.local(fromUTC: Date(), offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600)
    }
}

/// What the spells' cards need from the page that holds them.
struct SpellCardEnvironment: ViewModifier {
    let deck: SpellDeck
    @Environment(Router.self) private var router
    /// Bumped each time Home appears; animations that run once per appearance (Palette's fan-out) key off it.
    @State private var appearances = 0

    func body(content: Content) -> some View {
        content
            .environment(
                \.castSpell,
                SpellCast { spell in
                    if let data = deck.data { SpellCaster.cast(spell, data: data, router: router) }
                }
            )
            .environment(\.homeAppearance, appearances)
            .onAppear { appearances += 1 }
    }
}

/// Darkens the lower part of a photo that fills a tile, so the title on it stays readable.
struct SpellPhotoShade: View {
    var body: some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.78), location: 1)],
            startPoint: .top, endPoint: .bottom)
    }
}

extension SpellTileSize {
    /// Corner radius in points.
    var radius: CGFloat { self == .large ? 28 : 24 }
}

extension EnvironmentValues {
    /// A corner radius for every tile of a page, instead of the size's own.
    @Entry var spellTileRadius: CGFloat?
    /// The tiles may be much bigger than on iPhone, so drawn art grows with them.
    @Entry var spellTileFills = false
}

private struct SpellTileHeightKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    /// A spell tile's height in the bento, where the iPad stretches tiles to line up with their neighbors.
    var spellTileHeight: CGFloat? {
        get { self[SpellTileHeightKey.self] }
        set { self[SpellTileHeightKey.self] = newValue }
    }
}

/// The glass surface every spell card shares. It is as wide as its place, also when the art inside is wider.
struct SpellCardShell<Content: View>: View {
    var size: SpellTileSize
    /// False for cards whose art covers the whole tile: the blur behind would never show but
    /// would still be redrawn every frame. Those get only the glass edge.
    var glass = true
    @Environment(\.spellTileHeight) private var heightOverride
    @Environment(\.spellTileRadius) private var radiusOverride
    @ViewBuilder var content: Content

    var body: some View {
        let radius = radiusOverride ?? size.radius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if glass {
                content
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frame(height: heightOverride ?? size.height)
                    .glass(cornerRadius: radius, fill: 0.07, stroke: 0.16)
            } else {
                content
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frame(height: heightOverride ?? size.height)
                    .background(Tokens.solidGlass, in: shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            }
        }
        .clipShape(shape)
        .contentShape(shape)
        .hoverEffect(.lift)
    }
}

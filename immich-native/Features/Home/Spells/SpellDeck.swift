import SwiftUI

/// What the deck derives from the whole library. Built off the main thread whenever
/// the library index changes, so scrolling Home never recomputes it.
nonisolated struct SpellDeckData: Sendable {
    var availability: [SpellID: SpellAvailability] = [:]
    var yearsAgo: [Spells.YearGroup] = []
    var months: [Spells.MonthGroup] = []
    /// Month (1...12) → 2–3 colours from that month's thumbhashes.
    var monthColours: [Int: [Color]] = [:]
    /// A day to show on Spin's reels before the first spin.
    var spinPreview: Spells.SpinDay?
    var yearRange: ClosedRange<Int> = 2000...2000
    /// Every Live Photo, newest first. Live portraits hangs the first few and opens the Viewer over all of them.
    var liveAssets: [Asset] = []
    var trip: Trip?
    /// The last trip's located assets, oldest first.
    var tripAssets: [Asset] = []
    var tripPhotos: [Asset] = []

    /// `tripAssets` are the assets of `trip` (looked up by the caller, which has the library index).
    static func build(assets: [Asset], namedPeopleCount: Int, trip: Trip?, tripAssets: [Asset], today: Date) -> SpellDeckData {
        var d = SpellDeckData()
        d.availability = Spells.availability(assets: assets, namedPeopleCount: namedPeopleCount, lastTrip: trip, today: today)
        d.liveAssets = Spells.livePortraits(assets, limit: .max)
        d.trip = trip
        d.tripAssets = Spells.tripAssets(tripAssets)
        d.tripPhotos = Spells.tripPhotos(d.tripAssets)
        d.yearsAgo = Spells.yearsAgoToday(assets, today: today)
        d.months = Spells.colourOfYear(assets, today: today)
        for m in d.months where !m.assets.isEmpty { d.monthColours[m.month] = monthColours(m.assets) }
        d.spinPreview = Spells.spinDay(assets)
        let years = assets.lazy.filter { !$0.isTrashed }.map { LocalClock.year($0.localDate) }
        if let lo = years.min(), let hi = years.max() { d.yearRange = lo...hi }
        return d
    }

    /// Used for a month whose photos have no thumbhashes.
    static let neutral: [Color] = [Color(hex: 0x6B4CFF), Color(hex: 0x1FA2A8)]

    /// Colours for one month: the ambient palette code run over up to 16 thumbhashes spread across the month.
    static func monthColours(_ assets: [Asset]) -> [Color] {
        let withHash = assets.filter { $0.thumbhash != nil }
        guard !withHash.isEmpty else { return neutral }
        let n = min(16, withHash.count)
        var pixels: [UInt8] = []
        var side = 32
        var used = 0
        for i in 0..<n {
            let a = withHash[i * withHash.count / n]
            guard let hash = a.thumbhash, let rgba = Thumbhash.decode(base64: hash), rgba.width * rgba.height * 4 == rgba.pixels.count else { continue }
            side = rgba.width
            pixels += rgba.pixels
            used += 1
        }
        guard used > 0 else { return neutral }
        return Palette.extract(Thumbhash.RGBA(width: side, height: side * used, pixels: pixels)).colors
    }
}

/// "Spells": a section of small glass cards, each doing one thing with the library.
/// A spell shows only when the library has data for it; nothing shows while the library loads.
struct SpellDeckView: View {
    @Environment(Session.self) private var session
    @State private var data: SpellDeckData?

    private struct Key: Equatable { let ready: Bool; let revision: Int; let dayKey: Int; let namedPeople: Int; let tripID: String? }

    var body: some View {
        let visible = data.map(visibleSpells) ?? []
        // Years ago today and Spin come and go with the calendar; only the data spells can "appear".
        let hasLockedSpell = data.map { d in [SpellID.livePortraits, .peopleOverTime, .lastTrip].contains { d.availability[$0]?.isAvailable != true } } ?? false
        VStack(alignment: .leading, spacing: 12) {
            if let data, !visible.isEmpty {
                header(hint: hasLockedSpell).rise(delay: 0.05)
                ForEach(Array(visible.enumerated()), id: \.element) { i, spell in
                    card(spell, data: data).rise(delay: 0.1 + Motion.stagger(i, step: 0.08))
                }
            }
        }
        .task(id: Key(ready: session.library.state == .ready, revision: session.library.revision, dayKey: LocalClock.dayKey(Self.today()),
                      namedPeople: session.people.named.count, tripID: session.library.lastTrip?.id)) {
            guard session.library.state == .ready else { data = nil; return }
            let assets = session.library.assets
            let named = session.people.named.count
            let trip = session.library.lastTrip
            let tripAssets = trip.map { session.library.assets(ids: Array($0.assetIDs.prefix(400))) } ?? []
            let today = Self.today()
            data = await Task.detached {
                SpellDeckData.build(assets: assets, namedPeopleCount: named, trip: trip, tripAssets: tripAssets, today: today)
            }.value
        }
    }

    private func visibleSpells(_ data: SpellDeckData) -> [SpellID] {
        SpellPreferences().visible { data.availability[$0]?.isAvailable == true }
    }

    /// `hint`: some spell has no data yet, so say more can appear.
    private func header(hint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Spells").font(.headline.weight(.bold)).foregroundStyle(.white)
                Spacer()
                // The action arrives with "Hold to arrange".
                Text("Hold to arrange").font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
            if hint {
                Text("More appear as faces, places and Live Photos turn up.").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    @ViewBuilder private func card(_ spell: SpellID, data: SpellDeckData) -> some View {
        switch spell {
        case .yearsAgoToday: YearsAgoTodayCard(groups: data.yearsAgo, today: Self.today())
        case .colourOfYear: ColourOfYearCard(months: data.months, colours: data.monthColours, today: Self.today())
        case .livePortraits: LivePortraitsCard(photos: data.liveAssets)
        case .peopleOverTime: PeopleOverTimeCard()
        case .lastTrip: if let trip = data.trip { LastTripCard(trip: trip, assets: data.tripAssets, photos: data.tripPhotos) }
        case .spin: SpinCard(preview: data.spinPreview, yearRange: data.yearRange)
        case .play: PlayRowCard()
        }
    }

    /// Today's wall-clock date, read in the GMT calendar `LocalClock` uses.
    static func today() -> Date {
        LocalClock.local(fromUTC: Date(), offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600)
    }
}

/// The glass surface every spell card shares.
struct SpellCardShell<Content: View>: View {
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .glass(cornerRadius: 26, fill: 0.07, stroke: 0.16)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .hoverEffect(.lift)
    }
}

import SwiftUI
import UIKit

/// Years ago today, with the years inside each other (`YearsDepthTile`). On iPhone the front year's photo flies from
/// the tile into the page.
struct YearsAgoTodayCard: View {
    let size: SpellTileSize
    let allGroups: [Spells.YearGroup]  // newest year first
    let today: Date
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var tile = YearsAgoTodayTile()
    @State private var onScreen = false
    /// The sharp photos are loaded from the first time the tile is on screen.
    @State private var hasBeenSeen = false
    @State private var peopleDay: Int?
    @State private var peopleByAssetID: YearsAgoTodayPeopleStore.PeopleByAssetID = [:]
    /// The years whose people have been answered for.
    @State private var answeredYears: Set<Int> = []

    /// Without the photos just deleted, which the library hasn't dropped yet.
    private var groups: [Spells.YearGroup] {
        let removed = session.actions.removedIDs
        guard !removed.isEmpty else { return allGroups }
        let left = allGroups.compactMap { group in
            let assets = group.assets.filter { !removed.contains($0.id) }
            return assets.isEmpty ? nil : Spells.YearGroup(year: group.year, assets: assets)
        }
        return left.isEmpty ? allGroups : left
    }
    private var summary: String { SpellSubtitle.yearsAgo(groups: groups) }
    /// The flight and the corridor page are the iPhone's.
    private var opensCorridor: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var canSwipe: Bool { groups.count > 1 }
    private var years: [Int] { groups.map(\.year) }
    private var frontYearShown: Int? { YearsAgoTodayNavigation.fan(years, front: tile.frontYear).front }
    private var frontSubtitle: String? { frontYearShown.map(subtitle) }
    private var frontIndex: Int { frontYearShown.flatMap(years.firstIndex(of:)) ?? 0 }
    /// The years whose photos are on the tile.
    private var tileIndices: Range<Int> { YearsWindows.indices(around: frontIndex, count: groups.count) }
    private var tileYears: [Int] { tileIndices.map { years[$0] } }

    private func subtitle(_ year: Int) -> String { Spells.yearsAgoTodaySubtitle(LocalClock.year(today) - year) }

    private struct Lookup: Equatable {
        let dayKey: Int
        let years: [Int]
        let shouldLoad: Bool
    }

    var body: some View {
        let online = app.network.isOnline
        let _ = configureTile()
        let lookup = Lookup(
            dayKey: LocalClock.dayKey(today), years: tileYears.sorted(),
            shouldLoad: online && onScreen)
        interactiveCard(people: online && peopleDay == lookup.dayKey ? peopleByAssetID : nil)
            .onScrollVisibilityChange(threshold: 0.05) {
                onScreen = $0
                if $0 { hasBeenSeen = true }
            }
            .background { PhotoFlightAnchorView(anchor: tile.anchor) }
            .onAppear { if opensCorridor { router.yearsAgoTile = tile } }
            .onChange(of: lookup.dayKey) { tile.reset() }
            // Photos came or went: the same year stays in front, wherever it is now.
            .onChange(of: years) { tile.motion.position = Double(frontIndex) }
            .task(id: lookup) { await fetchPeople(lookup) }
    }

    /// What the flight to the page and back needs to know about the tile.
    private func configureTile() {
        tile.dayKey = LocalClock.dayKey(today)
        tile.groups = groups
        tile.cornerRadius = size.radius
    }

    /// The photo that stands for a year on the tile.
    private func cover(of group: Spells.YearGroup, people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> Asset? {
        if let id = tile.pinned[group.year], let asset = group.assets.first(where: { $0.id == id }) { return asset }
        return Spells.yearsAgoTodayCover(group.assets, peopleByAssetID: people)
    }

    private func open(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) {
        guard opensCorridor, let year = frontYearShown, let group = groups.first(where: { $0.year == year }),
            let front = cover(of: group, people: people)
        else {
            return router.open(outOf: padHoleObject) {
                SpellCaster.openYearsAgoToday(today: today, initialYear: frontYearShown, router: router)
            }
        }
        let section = router.section
        // A second tap while the page is coming.
        if case .yearsAgoToday? = router.paths[section]?.last { return }
        router.yearsAgoTile = tile
        // The corridor asks about the front year and the two behind it first.
        let asked = years.dropFirst(frontIndex).prefix(3)
        router.yearsCorridorOpening = YearsCorridorOpening(
            year: year, assetID: front.id, people: asked.allSatisfy(answeredYears.contains) ? peopleByAssetID : nil)
        tile.show(year: year, assetID: front.id, dayKey: tile.dayKey)
        let route = Route.yearsAgoToday(dayKey: tile.dayKey, initialYear: year)
        if !reduceMotion,
            YearsAgoFlight.open(
                route, from: tile, asset: front, router: router, section: section, pipeline: session.pipeline)
        {
            Haptics.tap()
        } else {
            SpellCaster.openYearsAgoToday(today: today, initialYear: year, router: router)
        }
    }

    @ViewBuilder private func interactiveCard(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        if canSwipe {
            card(people: people)
                .gesture(swipe)
                .accessibilityHint("Double-tap to open. Swipe up or down to change year.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(.older)
                    case .decrement: move(.newer)
                    @unknown default: break
                    }
                }
        } else {
            // One year has nowhere to go, but the swipe must not count as a tap and open the page.
            card(people: people).gesture(swipe)
        }
    }

    private var swipe: HorizontalPan {
        HorizontalPan { translation, finished in
            if finished {
                move(YearsAgoTodayNavigation.swipeStep(translation))
            } else if !reduceMotion {
                tile.motion.position = YearsWindows.position(
                    dragging: translation.width, from: frontIndex, count: groups.count,
                    tileWidth: tile.motion.tileWidth)
            }
        }
    }

    private func card(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        Button {
            open(people: people)
        } label: {
            SpellCardShell(size: size, glass: false) {
                depthTile(people: people)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Years ago today, \(summary)")
        .accessibilityValue(frontYearShown.map { "\(String($0)), \(frontSubtitle ?? "")" } ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(people: people) }
    }

    private func depthTile(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        let layers = tileIndices.compactMap { index in
            cover(of: groups[index], people: people).map {
                YearsDepthTile.Layer(index: index, year: groups[index].year, cover: $0)
            }
        }
        let day = LocalClock.string(today, .dayMonth)
        return YearsDepthTile(
            size: size, layers: layers, kickers: years.map { "\(day) · \(subtitle($0))" }, front: frontIndex,
            motion: tile.motion, loadsSharp: hasBeenSeen)
    }

    private func fetchPeople(_ lookup: Lookup) async {
        if peopleDay != lookup.dayKey {
            peopleDay = lookup.dayKey
            peopleByAssetID = [:]
            answeredYears = []
        }
        guard lookup.shouldLoad else { return }
        let store = session.yearsAgoTodayPeople
        let day = today
        await withTaskGroup(of: (Int, YearsAgoTodayPeopleStore.PeopleByAssetID).self) { tasks in
            for year in lookup.years {
                tasks.addTask { (year, await store.people(today: day, years: [year])) }
            }
            for await (year, people) in tasks where !Task.isCancelled {
                peopleByAssetID.merge(people, uniquingKeysWith: { _, new in new })
                answeredYears.insert(year)
            }
        }
    }

    private func move(_ step: YearsAgoTodayNavigation.Step?) {
        let next = step.flatMap { YearsAgoTodayNavigation.nextYear(years, front: tile.frontYear, step: $0) }
        // No bounce for the windows: past its year, the photo behind would show around the edges.
        let settle = Animation.smooth(duration: 0.55)
        withAnimation(reduceMotion ? Motion.fade : settle) {
            if let next { tile.frontYear = next }
            tile.motion.position = Double(next.flatMap(years.firstIndex(of:)) ?? frontIndex)
        }
        if next != nil { Haptics.tick() }
    }
}

/// Icon then text, tight, for a card's small kicker line.
struct SpellKickerLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

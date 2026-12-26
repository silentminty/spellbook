import SwiftUI

/// What a spell does when it is cast. Tiles can also pass along the subject they show.
enum SpellCaster {
    /// Whether casting the spell does anything. The stand-ins still waiting for their action don't.
    nonisolated static func casts(_ spell: SpellID) -> Bool {
        switch spell {
        case .yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play,
            .passport, .impossibleDay, .silver, .wideWorld:
            true
        case .goldenHour, .whereItBegan:
            false
        }
    }

    /// Casts the spell: a light haptic, then its action. Does nothing for spells that don't cast.
    @MainActor static func cast(_ spell: SpellID, data: SpellDeckData, router: Router) {
        guard casts(spell) else { return }
        switch spell {
        case .yearsAgoToday:
            guard !data.yearsAgo.isEmpty else { return }
            openYearsAgoToday(today: SpellDeckView.today(), router: router)
        case .colorOfYear:
            Haptics.tap()
            router.push(.palette(year: LocalClock.year(SpellDeckView.today())))
        case .livePortraits:
            openLivePortraits(router: router)
        case .peopleOverTime:
            Haptics.tap()
            router.push(.people(nil))
        case .lastTrip:
            Haptics.tap()
            router.push(.trips)
        case .spin:
            openSpin(startSpinning: true, router: router)
        case .play:
            openEchoes(router: router)
        case .passport:
            openAtlas(router: router)
        case .impossibleDay:
            openDaydream(router: router)
        case .silver:
            openByHeart(router: router)
        case .wideWorld:
            openWideWorld(router: router)
        case .goldenHour, .whereItBegan:
            break
        }
    }

    @MainActor static func openDaydream(minute: Int? = nil, from tile: SpellTile? = nil, router: Router) {
        if router.openDaydream(at: minute, from: tile) { Haptics.tap() }
    }

    @MainActor static func openWideWorld(assetID: String? = nil, router: Router) {
        if router.openWideWorld(at: assetID) { Haptics.tap() }
    }

    @MainActor static func openYearsAgoToday(today: Date, initialYear: Int? = nil, router: Router) {
        // A second tap while the page is coming.
        if case .yearsAgoToday? = router.paths[router.section]?.last { return }
        Haptics.tap()
        router.push(.yearsAgoToday(dayKey: LocalClock.dayKey(today), initialYear: initialYear))
    }

    @MainActor static func openLivePortraits(assetID: String? = nil, from tile: SpellTile? = nil, router: Router) {
        Haptics.tap()
        router.open(.livePortraits(assetId: assetID), from: tile)
    }

    @MainActor static func openAtlas(at place: GeoPoint? = nil, router: Router) {
        if router.openAtlas(at: place) { Haptics.tap() }
    }

    @MainActor static func openEchoes(stationID: String? = nil, router: Router) {
        if case .play? = router.paths[.home]?.last { return }
        Haptics.tap()
        router.push(.play(stationID: stationID), in: .home)
    }

    /// Opens the By heart page on the current favorite, with its arrival. The Bento tile passes `.standingStill`,
    /// because it shows the favorite itself.
    @MainActor static func openByHeart(
        opening: ByHeartOpening = .arrival, from tile: SpellTile? = nil, router: Router
    ) {
        if case .byHeart? = router.paths[.home]?.last { return }
        Haptics.tap()
        router.open(.byHeart(opening: opening), from: tile)
    }

    /// Opens the projector, optionally entering with the lamp already off and the tray ready to run.
    @MainActor static func openSpin(startSpinning: Bool = false, from tile: SpellTile? = nil, router: Router) {
        if case .spin? = router.paths[.home]?.last { return }
        Haptics.tap()
        router.open(.spin(startSpinning: startSpinning), from: tile)
    }
}

/// The deck's cast action, handed to its tiles so a tap casts through `SpellCaster`.
struct SpellCast {
    var run: (SpellID) -> Void = { _ in }
    func callAsFunction(_ spell: SpellID) { run(spell) }
}

private struct SpellCastKey: EnvironmentKey { static let defaultValue = SpellCast() }

extension EnvironmentValues {
    var castSpell: SpellCast {
        get { self[SpellCastKey.self] }
        set { self[SpellCastKey.self] = newValue }
    }
}

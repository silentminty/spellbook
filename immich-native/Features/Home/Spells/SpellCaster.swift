import SwiftUI

/// What a spell does when it is cast: one place for every spell's action, so a tile and a star
/// do exactly the same thing.
enum SpellCaster {
    /// Whether casting the spell does anything. The stand-ins still waiting for their action don't.
    nonisolated static func casts(_ spell: SpellID) -> Bool {
        switch spell {
        case .yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play,
             .passport, .impossibleDay:
            true
        case .silver, .wideWorld, .goldenHour, .whereItBegan:
            false
        }
    }

    /// Casts the spell: a light haptic, then its action. Does nothing for spells that don't cast.
    /// Spin picks a random day and opens the Viewer there; its tile spins its reels first, then
    /// calls `openSpinDay` itself.
    @MainActor static func cast(_ spell: SpellID, data: SpellDeckData, router: Router, session: Session) {
        guard casts(spell) else { return }
        switch spell {
        case .yearsAgoToday:
            guard !data.yearsAgo.isEmpty else { return }
            openYearsAgoToday(today: SpellDeckView.today(), router: router)
        case .colorOfYear:
            guard let month = data.months.last(where: { !$0.assets.isEmpty })?.month else { return }
            Haptics.tap()
            openMonth(month, router: router)
        case .livePortraits:
            Haptics.tap()
            router.openViewer(data.liveAssets, at: 0)
        case .peopleOverTime:
            Haptics.tap()
            router.go(.people)
        case .lastTrip:
            guard let trip = data.trip else { return }
            Haptics.tap()
            session.places.focus(trip)
            router.go(.places)
        case .spin:
            Haptics.tap()
            guard let day = Spells.spinDay(session.library.assets) else { return }
            openSpinDay(day, router: router, session: session)
        case .play:
            Haptics.tap()
            router.push(.play)
        case .passport:
            Haptics.tap()
            router.go(.places)
        case .impossibleDay:
            Haptics.tap()
            router.push(.impossibleDay(nil))
        case .silver, .wideWorld, .goldenHour, .whereItBegan:
            break
        }
    }

    @MainActor static func openYearsAgoToday(today: Date, initialYear: Int? = nil, router: Router) {
        Haptics.tap()
        router.push(.yearsAgoToday(dayKey: LocalClock.dayKey(today), initialYear: initialYear))
    }

    /// Opens All photos at the given month of this year (Color of your year's bars).
    @MainActor static func openMonth(_ month: Int, router: Router) {
        router.allPhotosMonth = LocalClock.date(year: LocalClock.year(SpellDeckView.today()), month: month)
        router.go(.allPhotos)
    }

    /// Opens the Viewer on Spin's chosen day, over the whole library.
    @MainActor static func openSpinDay(_ day: Spells.SpinDay, router: Router, session: Session) {
        guard let first = day.assets.first else { return }
        router.openViewer(first, in: session.library.assets, followsTimeline: true)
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

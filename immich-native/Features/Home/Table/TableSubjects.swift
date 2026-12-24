import Foundation

/// What the spells' objects show, the same as their Bento tiles do, with each one's data line and its page.
@MainActor struct TableSubjects {
    let today: Date
    /// The oldest and the newest year in the library.
    let years: ClosedRange<Int>?
    let yearsAgo: [Spells.YearGroup]
    let palette: SpellPalette?
    /// The sound the Echoes tile is on. Reading it doesn't move the radio.
    let station: EchoesTuning.Station?
    let favorites: Int
    /// The four most photographed named people.
    let people: [PersonInfo]
    let atlas: AtlasStore

    init(session: Session, data: SpellDeckData?, years: ClosedRange<Int>?) {
        today = SpellDeckView.today()
        self.years = years
        yearsAgo = data?.yearsAgo ?? []
        palette = data?.palette
        station = session.echoes.tileStation(day: today)
        favorites = session.byHeart.count
        people = Array(session.people.named.prefix(4))
        atlas = session.atlas
    }

    /// The line under a spell's name, as on its Bento tile.
    func line(_ spell: SpellID) -> String? {
        switch spell {
        case .yearsAgoToday: yearsAgo.isEmpty ? nil : SpellSubtitle.yearsAgo(groups: yearsAgo)
        case .play: station.map { SpellSubtitle.echoes(sound: $0.clip.moment.sound.name, year: $0.clip.recording.year) }
        case .silver: favorites > 0 ? SpellSubtitle.favorites(favorites) : nil
        case .passport: atlas.library?.coverage.tileLine
        case .peopleOverTime: people.first.map { SpellSubtitle.firstName($0.name) }
        case .colorOfYear: SpellSubtitle.paletteLine(palette: palette, today: today)
        default: nil
        }
    }

    /// Opens a spell's page on what its object shows.
    func open(_ spell: SpellID, data: SpellDeckData, router: Router) {
        switch spell {
        case .yearsAgoToday:
            guard let front = yearsAgo.first else { return }
            SpellCaster.openYearsAgoToday(today: today, initialYear: front.year, router: router)
        case .play:
            SpellCaster.openEchoes(stationID: station?.id, router: router)
        case .silver:
            // The locket shows the favorite itself, so the page opens on it without its arrival.
            SpellCaster.openByHeart(opening: .standingStill, router: router)
        case .passport:
            SpellCaster.openAtlas(at: atlas.tilePoint, router: router)
        case .peopleOverTime:
            open(person: people.first, router: router)
        default:
            SpellCaster.cast(spell, data: data, router: router)
        }
    }

    func open(person: PersonInfo?, router: Router) {
        Haptics.tap()
        router.push(.people(person?.id))
    }
}

import SwiftUI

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
    /// Today's portrait, and how many Live Photos there are.
    let portrait: Asset?
    let livePhotos: Int
    /// The trip that ended last and its pop-up map. Nil before the first trip.
    let trip: (story: TripStory.Saved, scene: TripScene)?
    /// The photo Spin is on: its day, and its color from the thumbhash.
    struct Slide {
        let id: String
        let dayKey: Int
        let color: Color
    }
    let spin: Slide?
    let spinReady: Bool
    /// The photo of today's Daydream closest to `now`.
    let daydream: Asset?
    /// Wide world's place of the day, with what it is called.
    let wideWorld: (photo: Asset, place: String?)?

    init(session: Session, data: SpellDeckData?, years: ClosedRange<Int>?, now: Date, portrait: Asset?) {
        today = SpellDeckView.today()
        self.years = years
        yearsAgo = data?.yearsAgo ?? []
        palette = data?.palette
        station = session.echoes.tileStation(day: today)
        favorites = session.byHeart.count
        people = Array(session.people.named.prefix(4))
        atlas = session.atlas
        self.portrait = portrait
        livePhotos = data?.liveAssets.count ?? 0
        if let story = data?.tripStory, let scene = data?.tripScene {
            trip = (story, scene)
        } else {
            trip = nil
        }
        if let landing = session.spin.current {
            spin = Slide(id: landing.photo.id, dayKey: landing.day.dayKey, color: landing.color)
        } else {
            // At launch, the photo from last time until the library is sorted.
            spin = session.spin.lastPhoto.map {
                Slide(id: $0.id, dayKey: $0.dayKey, color: SpinTray.color(of: $0.thumbhash) ?? SpinTray.plainColor)
            }
        }
        spinReady = session.spin.current != nil
        let photos = session.daydream.photos
        daydream = DaydreamRules.closestIndex(in: photos, at: now).map { photos[$0] }
        wideWorld = session.wideWorld.today.map { ($0, session.wideWorld.name(for: $0)?.title) }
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
        case .livePortraits: portrait.map { LivePortraits.label(for: $0) } ?? "\(livePhotos.formatted()) Live Photos"
        case .spin: spin.map { SpellSubtitle.spinAge(LocalClock.dateFromDayKey($0.dayKey), today: today) }
        case .lastTrip: trip.map { SpellSubtitle.tripLine($0.story, today: today) } ?? "No trips yet"
        case .impossibleDay: daydream.map { DaydreamTile.Title($0).kicker }
        case .wideWorld: wideWorld.map { WideWorldTile.line(for: $0.photo, place: $0.place) }
        case .goldenHour, .whereItBegan: nil
        }
    }

    /// Opens a spell's page on what its object shows. `spinPicking`: the projector is picking a new day.
    func open(_ spell: SpellID, data: SpellDeckData, router: Router, spinPicking: Bool = false) {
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
        case .livePortraits:
            SpellCaster.openLivePortraits(assetID: portrait?.id, router: router)
        case .spin:
            SpellCaster.openSpin(startSpinning: !spinReady || spinPicking, router: router)
        case .impossibleDay:
            SpellCaster.openDaydream(minute: daydream.map { LocalClock.minuteOfDay($0.localDate) }, router: router)
        case .wideWorld:
            SpellCaster.openWideWorld(assetID: wideWorld?.photo.id, router: router)
        default:
            SpellCaster.cast(spell, data: data, router: router)
        }
    }

    func open(person: PersonInfo?, router: Router) {
        Haptics.tap()
        router.push(.people(person?.id))
    }
}

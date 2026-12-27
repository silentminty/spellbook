import Foundation
import Observation

/// Answers which spells fit a photo (`PhotoSpells`). What that needs from the whole library is prepared off the main
/// thread, and only while a photo page is open. Asking for a photo then only looks things up.
@Observable final class PhotoSpellStore {
    /// What the prepared parts are made from. Hearts aren't in it: they change neither a date nor a trip.
    struct Photos: Equatable {
        let revision: Int
        let removed: Set<String>
    }

    struct Source: Equatable {
        let photos: Photos
        let trips: [SavedTrip]

        /// Whether trips made from `self` still do for `now`. A photo removed since needs no new ones: it has no spells at
        /// all. One that was missing and came back does.
        func tripsHold(for now: Source) -> Bool {
            photos.revision == now.photos.revision && trips == now.trips
                && photos.removed.isSubset(of: now.photos.removed)
        }
    }

    private var dates = PhotoSpells.Dates()
    private var trips = PhotoSpells.Trips()
    @ObservationIgnored private var datesMadeFrom: Photos?
    @ObservationIgnored private var tripsMadeFrom: Source?

    private let library: LibraryIndex
    private let actions: AssetActions
    private let savedTrips: TripStore
    private let placeStates: PlaceStates
    private let byHeart: ByHeartStore
    private let atlas: AtlasStore
    private let wideWorld: WideWorldStore
    /// The library sorted out for trips. `Session` sets it, because it shares one with the Trips pages.
    @ObservationIgnored var libraryForTrips: () async -> TripSuggestions.Library? = { nil }

    init(
        library: LibraryIndex, actions: AssetActions, trips: TripStore, placeStates: PlaceStates,
        byHeart: ByHeartStore, atlas: AtlasStore, wideWorld: WideWorldStore
    ) {
        self.library = library
        self.actions = actions
        savedTrips = trips
        self.placeStates = placeStates
        self.byHeart = byHeart
        self.atlas = atlas
        self.wideWorld = wideWorld
    }

    /// The spells that fit `photo`, at most five. A view that asks is drawn again when the answer may have changed.
    func spells(for photo: Asset, people: [PhotoSpells.Person] = [], today: Date, from origin: SpellID? = nil)
        -> [PhotoSpell]
    {
        let known = PhotoSpells.Known(
            dates: dates, trips: trips, wideWorld: wideWorld.placeIDs, atlas: atlas.library,
            favorites: byHeart.library, removed: actions.removedIDs)
        return PhotoSpells.spells(for: photo, people: people, known: known, today: today, from: origin)
    }

    /// Runs while a photo page is open: prepares what is missing, and again when the photos or the trips change.
    func pageIsOpen() async {
        for await source in Observations({ [weak self] in self?.source }) {
            guard !Task.isCancelled else { return }
            if let source { await prepare(source) }
        }
    }

    /// Nil until the whole library is there.
    private var source: Source? {
        guard library.state == .ready else { return nil }
        return Source(photos: Photos(revision: library.revision, removed: actions.removedIDs), trips: savedTrips.trips)
    }

    private func prepare(_ source: Source) async {
        if datesMadeFrom != source.photos {
            let made = await Self.dates(library.assets, removed: source.photos.removed)
            guard !Task.isCancelled else { return }
            datesMadeFrom = source.photos
            if dates != made { dates = made }
        }
        guard tripsMadeFrom?.tripsHold(for: source) != true else { return }
        var made = PhotoSpells.Trips()
        if !source.trips.isEmpty {
            guard let library = await libraryForTrips(), !Task.isCancelled else { return }
            made = await Self.trips(source.trips, library: library, states: placeStates.knownStates)
            guard !Task.isCancelled else { return }
        }
        tripsMadeFrom = source
        if trips != made { trips = made }
    }

    @concurrent nonisolated private static func dates(_ assets: [Asset], removed: Set<String>) async
        -> PhotoSpells.Dates
    {
        PhotoSpells.Dates(assets, removed: removed)
    }

    @concurrent nonisolated private static func trips(
        _ saved: [SavedTrip], library: TripSuggestions.Library, states: PlaceStates.Table
    ) async -> PhotoSpells.Trips {
        PhotoSpells.Trips(saved, library: library, states: states)
    }
}

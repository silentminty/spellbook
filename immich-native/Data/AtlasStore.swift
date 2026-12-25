import Foundation
import Observation

/// The page and Home share one Atlas per session. The page's people filter only affects the page.
@Observable @MainActor final class AtlasStore {
    enum TileOpening { case firstPlace, newPlace }

    private(set) var library: Atlas.Library?
    private(set) var filteredLibrary: Atlas.Library?
    private(set) var pageRevision = 0
    private(set) var filter = PersonTimeline.Together()
    private(set) var appliedFilter = PersonTimeline.Together()
    var peoplePick: PersonTimeline.Together { requestedFilter ?? filter }
    private(set) var pendingPerson: String?
    private(set) var tileOpening: TileOpening? = .firstPlace
    private(set) var tilePlace: Atlas.TilePlace?
    private(set) var libraryRevision = 0
    private(set) var tileTurnRevision = 0
    /// The home picked in Settings, else the detected one. Kept on the device, so the earth can stand at home while the library is still loading.
    var home: GeoPoint? {
        didSet {
            guard home != oldValue else { return }
            defaults.set(home.flatMap { try? JSONEncoder().encode($0) }, forKey: homeKey)
        }
    }
    var homeCenter: GeoPoint? { home ?? library?.openingCenter }
    var displayedTilePlace: Atlas.TilePlace? {
        if let places = library?.tilePlaces, places.count == 1 { return places.first }
        return tileOpening != nil && home != nil ? nil : tilePlace
    }
    /// Where the tile's earth stands. Nil when nothing is known yet: the page then finds its own opening.
    var tilePoint: GeoPoint? {
        displayedTilePlace?.point ?? home ?? history.last ?? library?.openingCenter
    }

    var pageLibrary: Atlas.Library? { filteredLibrary ?? library }
    var isFiltering: Bool { selectionTask != nil || filterTask != nil }
    var spellAvailability: SpellAvailability? { library.map { Atlas.availability(count: $0.count) } }

    private let defaults: UserDefaults
    private let historyKey: String
    private let homeKey: String
    @ObservationIgnored private var history: [GeoPoint]
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var matchingIDs: Set<String>?
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    private var requestedFilter: PersonTimeline.Together?
    @ObservationIgnored private var peopleTask: Task<Void, Never>?
    private var selectionTask: Task<Void, Never>?
    private var filterTask: Task<Void, Never>?
    @ObservationIgnored private var tileTask: Task<Void, Never>?

    init(server: URL, defaults: UserDefaults = .standard, seed: UInt64 = UInt64.random(in: .min ... .max)) {
        self.defaults = defaults
        historyKey = "spells.atlas.places.\(server.absoluteString)"
        let stored = defaults.data(forKey: historyKey).flatMap { try? JSONDecoder().decode([GeoPoint].self, from: $0) }
        history = Array((stored ?? []).suffix(5))
        rng = SeededGenerator(seed: seed)
        homeKey = "spells.atlas.home.\(server.absoluteString)"
        home = defaults.data(forKey: homeKey).flatMap { try? JSONDecoder().decode(GeoPoint.self, from: $0) }
    }

    @discardableResult
    func updateLibrary(
        _ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]
    ) -> Task<Void, Never> {
        libraryTask?.cancel()
        let task = Task { [weak self] in
            guard let library = await Self.build(assets, removed: removed, favorites: favorites),
                !Task.isCancelled, let self
            else { return }
            self.libraryTask = nil
            self.cancelTileTurn()
            self.library = library
            self.libraryRevision &+= 1
            if self.filteredLibrary == nil { self.pageRevision &+= 1 }
            if let previous = self.tilePlace {
                self.tilePlace = library.tilePlace(containing: previous.photo.id)
                if self.tilePlace == nil, self.tileOpening == nil { self.tileOpening = .newPlace }
            }
            if let filtered = self.rebuildFilter() { await filtered.value }
        }
        libraryTask = task
        return task
    }

    /// Resolve the route against the published people filter. Only a later revision can add new matches.
    func photos(in area: Atlas.Library.OpenArea, openedAt revision: Int, omittingCountry: Bool) async throws -> Atlas
        .AreaPhotos?
    {
        try await pageLibrary?.photos(
            in: area, includingMatchesFrom: revision == pageRevision ? nil : library,
            omittingCountry: omittingCountry)
    }

    /// Both Atlas openings share the pending pick as well as the published lights.
    func requestPeopleFilter(
        _ pick: PersonTimeline.Together, anchor: String?,
        load: @escaping (String) async throws -> [PersonAsset], onFailure: @escaping (Error) -> Void
    ) {
        peopleTask?.cancel()
        cancelFilterChange()
        guard let anchor else { clearFilter(); return }
        requestedFilter = pick
        pendingPerson = anchor
        peopleTask = Task { [weak self] in
            do {
                let entries = try await load(anchor)
                try Task.checkCancellation()
                await self?.setFilter(pick, anchoredAt: anchor, entries: entries)?.value
                try Task.checkCancellation()
                self?.finishPeopleRequest()
            } catch {
                guard !Task.isCancelled, let self else { return }
                onFailure(error)
                var remaining = pick
                remaining.ids.removeAll { $0 == anchor }
                self.requestPeopleFilter(remaining, anchor: remaining.ids.last, load: load, onFailure: onFailure)
            }
        }
    }

    func navigationChanged(isOpen: Bool) {
        if !isOpen { clearFilter() }
    }

    private func finishPeopleRequest() {
        peopleTask = nil
        requestedFilter = nil
        pendingPerson = nil
    }

    /// After the People store supplies the selected anchor's timeline entries, match and regroup off
    /// the main actor. Until the result arrives, keep the lights that were already on the page.
    @discardableResult
    func setFilter(
        _ filter: PersonTimeline.Together, anchoredAt personID: String, entries: [PersonAsset]
    ) -> Task<Void, Never>? {
        cancelFilterChange()
        guard !filter.isEmpty else {
            clearFilter()
            return nil
        }
        self.filter = filter
        let task = Task { [weak self] in
            guard let ids = await Self.match(filter, personID: personID, entries: entries),
                !Task.isCancelled, let self
            else { return }
            while !Task.isCancelled {
                let revision = self.libraryRevision
                let result =
                    if let library = self.library {
                        await Self.build(library.assets, matching: ids)
                    } else {
                        nil as Atlas.Library?
                    }
                guard !Task.isCancelled else { return }
                // Library edits can land during the regroup. Publish the result for the latest library.
                guard revision == self.libraryRevision else { continue }
                self.filterTask?.cancel()
                self.filterTask = nil
                self.selectionTask = nil
                self.matchingIDs = ids
                self.appliedFilter = filter
                self.filteredLibrary = result
                self.pageRevision &+= 1
                return
            }
        }
        selectionTask = task
        return task
    }

    /// A new people pick can supersede a regroup before its own timeline has arrived.
    func cancelFilterChange() {
        selectionTask?.cancel()
        selectionTask = nil
        filter = appliedFilter
    }

    func clearFilter() {
        peopleTask?.cancel()
        finishPeopleRequest()
        cancelFilterChange()
        filterTask?.cancel()
        filterTask = nil
        let changed = filteredLibrary != nil
        filter = PersonTimeline.Together()
        appliedFilter = filter
        matchingIDs = nil
        filteredLibrary = nil
        if changed { pageRevision &+= 1 }
    }

    private func rebuildFilter() -> Task<Void, Never>? {
        filterTask?.cancel()
        guard let library, let matchingIDs else { return nil }
        let task = Task { [weak self] in
            guard let result = await Self.build(library.assets, matching: matchingIDs),
                !Task.isCancelled, let self
            else { return }
            self.filterTask = nil
            self.filteredLibrary = result
            self.pageRevision &+= 1
        }
        filterTask = task
        return task
    }

    func enteredBackground() {
        cancelTileTurn()
        tileOpening = library?.tilePlaces.count == 1 && tilePlace != nil ? nil : .newPlace
    }

    func cancelTileTurn() {
        tileTask?.cancel()
        tileTask = nil
    }

    /// Called when the Home tile is visible. A published choice becomes the tile's place and enters local history.
    @discardableResult
    func turnTile() -> Task<Void, Never>? {
        if let tileTask { return tileTask }
        guard tileOpening != nil, let library, library.isAvailable else { return nil }
        let recent = history, home = home, seed = rng.next()
        let task = Task { [weak self] in
            let place = await Self.choose(from: library.tilePlaces, recent: recent, home: home, seed: seed)
            guard !Task.isCancelled, let self else { return }
            self.tileTask = nil
            guard let place else { return }
            self.tilePlace = place
            self.tileOpening = nil
            if library.tilePlaces.count > 1 { self.tileTurnRevision &+= 1 }
            self.history = Array((self.history + [place.point]).suffix(5))
            if let data = try? JSONEncoder().encode(self.history) { self.defaults.set(data, forKey: self.historyKey) }
        }
        tileTask = task
        return task
    }

    func stop() {
        libraryTask?.cancel()
        libraryTask = nil
        peopleTask?.cancel()
        finishPeopleRequest()
        cancelFilterChange()
        filterTask?.cancel()
        filterTask = nil
        cancelTileTurn()
    }

    @concurrent nonisolated private static func build(
        _ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:], matching: Set<String>? = nil
    ) async -> Atlas.Library? {
        try? Atlas.Library(assets: assets, removed: removed, favorites: favorites, matching: matching)
    }

    @concurrent nonisolated private static func match(
        _ filter: PersonTimeline.Together, personID: String, entries: [PersonAsset]
    ) async -> Set<String>? {
        try? Atlas.matchingIDs(filter, anchoredAt: personID, entries: entries)
    }

    @concurrent nonisolated private static func choose(
        from places: [Atlas.TilePlace], recent: [GeoPoint], home: GeoPoint?, seed: UInt64
    ) async -> Atlas.TilePlace? {
        var rng = SeededGenerator(seed: seed)
        return try? Atlas.nextPlace(from: places, recent: recent, home: home, using: &rng)
    }
}

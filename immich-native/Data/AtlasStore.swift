import Foundation
import Observation

/// The page and Home share one Atlas per session. The page's people filter only affects the page.
@Observable @MainActor final class AtlasStore {
    enum TileOpening { case firstPlace, newPlace }

    private(set) var library: Atlas.Library?
    private(set) var filteredLibrary: Atlas.Library?
    private(set) var pageRevision = 0
    private(set) var filter = PersonTimeline.Together()
    private(set) var isFiltering = false
    private(set) var tileOpening: TileOpening? = .firstPlace
    private(set) var tilePlace: Atlas.TilePlace?

    var pageLibrary: Atlas.Library? { filteredLibrary ?? library }
    var spellAvailability: SpellAvailability? { library.map { Atlas.availability(count: $0.count) } }

    private let defaults: UserDefaults
    private let historyKey: String
    @ObservationIgnored private var history: [GeoPoint]
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var matchingIDs: Set<String>?
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var selectionTask: Task<Void, Never>?
    @ObservationIgnored private var filterTask: Task<Void, Never>?
    @ObservationIgnored private var tileTask: Task<Void, Never>?

    init(server: URL, defaults: UserDefaults = .standard, seed: UInt64 = UInt64.random(in: .min ... .max)) {
        self.defaults = defaults
        historyKey = "spells.atlas.places.\(server.absoluteString)"
        let stored = defaults.data(forKey: historyKey).flatMap { try? JSONDecoder().decode([GeoPoint].self, from: $0) }
        history = Array((stored ?? []).suffix(5))
        rng = SeededGenerator(seed: seed)
    }

    @discardableResult
    func updateLibrary(
        _ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]
    ) -> Task<Void, Never> {
        libraryTask?.cancel()
        let task = Task { [weak self] in
            guard let library = await Self.build(assets, removed: removed, favorites: favorites),
                  !Task.isCancelled, let self else { return }
            self.libraryTask = nil
            self.tileTask?.cancel()
            self.tileTask = nil
            self.library = library
            self.pageRevision &+= 1
            if let previous = self.tilePlace {
                self.tilePlace = library.tilePlace(containing: previous.photo.id)
                if self.tilePlace == nil, self.tileOpening == nil { self.tileOpening = .newPlace }
            }
            if let filtered = self.rebuildFilter() { await filtered.value }
        }
        libraryTask = task
        return task
    }

    /// After the People store supplies the selected anchor's timeline entries, match and regroup off
    /// the main actor. Until the result arrives, keep the lights that were already on the page.
    @discardableResult
    func setFilter(
        _ filter: PersonTimeline.Together, anchoredAt personID: String, entries: [PersonAsset]
    ) -> Task<Void, Never>? {
        clearPendingFilter()
        guard !filter.isEmpty else {
            clearFilter()
            return nil
        }
        self.filter = filter
        matchingIDs = nil
        isFiltering = true
        let task = Task { [weak self] in
            guard let ids = await Self.match(filter, personID: personID, entries: entries),
                  !Task.isCancelled, let self else { return }
            self.selectionTask = nil
            self.matchingIDs = ids
            if let filtered = self.rebuildFilter() { await filtered.value }
        }
        selectionTask = task
        return task
    }

    func clearFilter() {
        clearPendingFilter()
        filter = PersonTimeline.Together()
        matchingIDs = nil
        filteredLibrary = nil
        pageRevision &+= 1
        isFiltering = false
    }

    private func clearPendingFilter() {
        selectionTask?.cancel()
        selectionTask = nil
        filterTask?.cancel()
        filterTask = nil
    }

    private func rebuildFilter() -> Task<Void, Never>? {
        filterTask?.cancel()
        guard let library, let matchingIDs else { return nil }
        isFiltering = true
        let task = Task { [weak self] in
            guard let result = await Self.build(library.assets, matching: matchingIDs),
                  !Task.isCancelled, let self else { return }
            self.filterTask = nil
            self.filteredLibrary = result
            self.pageRevision &+= 1
            self.isFiltering = false
        }
        filterTask = task
        return task
    }

    func enteredBackground() {
        tileTask?.cancel()
        tileTask = nil
        tileOpening = library?.tilePlaces.count == 1 && tilePlace != nil ? nil : .newPlace
    }

    /// Called when the Home tile is visible. Only a completed turn is recorded in the server's local history.
    @discardableResult
    func turnTile() -> Task<Void, Never>? {
        if let tileTask { return tileTask }
        guard tileOpening != nil, let library, library.isAvailable else { return nil }
        let recent = history, seed = rng.next()
        let task = Task { [weak self] in
            let place = await Self.choose(from: library.tilePlaces, recent: recent, seed: seed)
            guard !Task.isCancelled, let self else { return }
            self.tileTask = nil
            guard let place else { return }
            self.tilePlace = place
            self.tileOpening = nil
            self.history = Array((self.history + [place.point]).suffix(5))
            if let data = try? JSONEncoder().encode(self.history) { self.defaults.set(data, forKey: self.historyKey) }
        }
        tileTask = task
        return task
    }

    func stop() {
        libraryTask?.cancel()
        libraryTask = nil
        clearPendingFilter()
        tileTask?.cancel()
        tileTask = nil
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
        from places: [Atlas.TilePlace], recent: [GeoPoint], seed: UInt64
    ) async -> Atlas.TilePlace? {
        var rng = SeededGenerator(seed: seed)
        return try? Atlas.nextPlace(from: places, recent: recent, using: &rng)
    }
}

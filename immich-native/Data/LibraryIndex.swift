import SwiftUI

/// Whole-library derived data: home, city counts. Loads every timeline
/// bucket in the background (cached on disk by `TimelineStore`).
@Observable final class LibraryIndex {
    enum State: Equatable { case idle, loading(Double), ready }

    private(set) var state: State = .idle
    private(set) var assets: [Asset] = []          // newest first
    private var hasCompleteTimeline = false
    var hasFreshCompleteTimeline: Bool { hasCompleteTimeline && lastRevision == timeline.revision }
    private(set) var geotagged: [Asset] = []
    private(set) var detectedHome: GeoPoint?
    private(set) var cityCounts: [(city: String, count: Int)] = []
    private(set) var homeCandidates: [HomeLocator.Candidate] = []
    private(set) var revision = 0

    var homeOverride: GeoPoint? {
        didSet {
            saveOverride()
            if homeOverride != oldValue { onHomeChange?() }
        }
    }
    var home: GeoPoint? { homeOverride ?? detectedHome }
    @ObservationIgnored var onHomeChange: (() -> Void)?

    private let timeline: TimelineStore
    private let client: ImmichClient
    private let defaults: UserDefaults
    private var loadTask: Task<Void, Never>?
    private var lastRevision = -1
    private let legacyOverrideKey: String
    private var overrideKey: String

    init(timeline: TimelineStore, client: ImmichClient, defaults: UserDefaults = .standard) {
        self.timeline = timeline
        self.client = client
        self.defaults = defaults
        legacyOverrideKey = "home.override.\(client.server.absoluteString)"
        overrideKey = legacyOverrideKey
        if let d = defaults.data(forKey: overrideKey), let p = try? JSONDecoder().decode(GeoPoint.self, from: d) {
            homeOverride = p
        }
    }

    func loadHomeOverride(userID: String) {
        let key = "home.override.account." + TripStore.accountFileName(server: client.server.absoluteString, userID: userID)
        guard key != overrideKey else { return }
        let stored = defaults.data(forKey: key)
        let legacy = defaults.data(forKey: legacyOverrideKey)
        overrideKey = key
        homeOverride = (stored ?? legacy).flatMap { try? JSONDecoder().decode(GeoPoint.self, from: $0) }
        // The server-wide value belongs to the first account loaded for this server.
        if legacy != nil { defaults.removeObject(forKey: legacyOverrideKey) }
    }

    private func saveOverride() {
        if let homeOverride, let d = try? JSONEncoder().encode(homeOverride) {
            defaults.set(d, forKey: overrideKey)
        } else {
            defaults.removeObject(forKey: overrideKey)
        }
    }

    /// Starts (or resumes) the full load; cheap if already loaded.
    func ensureLoaded() {
        if state == .ready, timeline.revision == lastRevision, timeline.hasCompleteSnapshot == hasCompleteTimeline { return }
        guard loadTask == nil else { return }
        loadTask = Task {
            if state != .ready { state = .loading(0) }
            await timeline.loadAll { p in
                Task { @MainActor in if case .loading = self.state { self.state = .loading(p) } }
            }
            await recompute()
            state = .ready
            loadTask = nil
        }
    }

    func cancel() { loadTask?.cancel() }

    func recompute() async {
        let timelineRevision = timeline.revision
        let complete = timeline.hasCompleteSnapshot
        let all = timeline.loadedAssets
        let result = await Self.derive(all)
        assets = all
        hasCompleteTimeline = complete
        lastRevision = timelineRevision
        geotagged = result.geotagged
        detectedHome = result.home
        homeCandidates = result.candidates
        cityCounts = result.cities
        revision += 1
    }

    private struct Derived: Sendable {
        let geotagged: [Asset]
        let home: GeoPoint?
        let candidates: [HomeLocator.Candidate]
        let cities: [(city: String, count: Int)]
    }

    @concurrent nonisolated private static func derive(_ all: [Asset]) async -> Derived {
        let geo = all.filter { $0.coordinate != nil }
        let candidates = HomeLocator.candidates(geo)
        let detected = candidates.first?.point
        var cities: [String: Int] = [:]
        for a in all { if let c = a.city { cities[c, default: 0] += 1 } }
        let ranked = cities.sorted { $0.value > $1.value }.map { (city: $0.key, count: $0.value) }
        return Derived(geotagged: geo, home: detected, candidates: candidates, cities: ranked)
    }

    func asset(_ id: String) -> Asset? { timeline.asset(id) }

    func assets(ids: [String]) -> [Asset] {
        let set = Set(ids)
        return assets.filter { set.contains($0.id) }
    }

    var years: [Int] {
        guard let o = timeline.oldest, let n = timeline.newest else { return [] }
        return Array(LocalClock.year(o)...LocalClock.year(n))
    }
}

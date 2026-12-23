import SwiftUI

/// Whole-library derived data: home, city counts. Loads every timeline
/// bucket in the background (cached on disk by `TimelineStore`).
@Observable final class LibraryIndex {
    enum State: Equatable { case idle, loading(Double), ready }

    private(set) var state: State = .idle
    private(set) var assets: [Asset] = []          // newest first
    private(set) var geotagged: [Asset] = []
    private(set) var detectedHome: GeoPoint?
    private(set) var cityCounts: [(city: String, count: Int)] = []
    private(set) var homeCandidates: [HomeLocator.Candidate] = []
    private(set) var revision = 0

    var homeOverride: GeoPoint? {
        didSet { saveOverride() }
    }
    var home: GeoPoint? { homeOverride ?? detectedHome }

    private let timeline: TimelineStore
    private let client: ImmichClient
    private var loadTask: Task<Void, Never>?
    private var lastRevision = -1
    private let overrideKey: String

    init(timeline: TimelineStore, client: ImmichClient) {
        self.timeline = timeline
        self.client = client
        overrideKey = "home.override.\(client.server.absoluteString)"
        if let d = UserDefaults.standard.data(forKey: overrideKey), let p = try? JSONDecoder().decode(GeoPoint.self, from: d) {
            homeOverride = p
        }
    }

    private func saveOverride() {
        if let homeOverride, let d = try? JSONEncoder().encode(homeOverride) {
            UserDefaults.standard.set(d, forKey: overrideKey)
        } else {
            UserDefaults.standard.removeObject(forKey: overrideKey)
        }
    }

    /// Starts (or resumes) the full load; cheap if already loaded.
    func ensureLoaded() {
        if state == .ready, timeline.revision == lastRevision { return }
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
        lastRevision = timeline.revision
        let all = timeline.loadedAssets
        let result = await Self.derive(all)
        assets = all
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

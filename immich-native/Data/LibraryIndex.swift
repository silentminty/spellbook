import SwiftUI

/// The whole library as one sorted list, with what follows from it: home, city counts. Loads every month in the
/// background once `ensureLoaded()` has been called, and follows the timeline by itself from then on: one rebuild for
/// a batch of changes (see `RebuildTiming`).
///
/// Hearts and removals made in the app don't start a rebuild. Whoever shows these photos lays them over
/// (`AssetActions.removedIDs` and `favoriteOverrides`), also after a rebuild has taken them in.
@Observable final class LibraryIndex {
    enum State: Equatable { case idle, loading(Double), ready }

    /// What the wait before a rebuild is measured with. Tests bring their own.
    struct Timer {
        var now: () -> Duration
        var sleep: (Duration) async throws -> Void

        static var system: Timer {
            let start = ContinuousClock.now
            return Timer(now: { ContinuousClock.now - start }, sleep: { try await Task.sleep(for: $0) })
        }
    }

    private(set) var state: State = .idle
    /// In the order of `ByHeart.newestFirst`.
    private(set) var assets: [Asset] = []
    private var hasCompleteTimeline = false
    /// Every month is here, and nothing but hearts and removals made in the app has changed since. Only then does a
    /// missing photo mean that the server doesn't have it.
    var hasFreshCompleteTimeline: Bool { hasCompleteTimeline && hasCurrentPhotos }
    private var hasCurrentPhotos: Bool { builtServerRevision == timeline.serverRevision }
    private(set) var geotagged: [Asset] = []
    private(set) var detectedHome: GeoPoint?
    private(set) var cityCounts: [(city: String, count: Int)] = []
    private(set) var homeCandidates: [HomeLocator.Candidate] = []
    /// Goes up when the photos have changed, other than by hearts and removals made in the app.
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
    @ObservationIgnored private let timer: Timer
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var ended = false
    /// The timeline's revisions that `assets` was made from.
    private var builtServerRevision = -1
    @ObservationIgnored private var builtRevision = -1
    /// The server's list whose missing months were asked for last.
    @ObservationIgnored private var triedList: Date?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// When the first change came that no rebuild has taken in, and the timeline's revision at the latest one.
    @ObservationIgnored private var firstChange: Duration?
    @ObservationIgnored private var noticedRevision = -1
    private let legacyOverrideKey: String
    private var overrideKey: String

    init(timeline: TimelineStore, client: ImmichClient, defaults: UserDefaults = .standard, timer: Timer = .system) {
        self.timeline = timeline
        self.client = client
        self.defaults = defaults
        self.timer = timer
        legacyOverrideKey = "home.override.\(client.server.absoluteString)"
        overrideKey = legacyOverrideKey
        if let d = defaults.data(forKey: overrideKey), let p = try? JSONDecoder().decode(GeoPoint.self, from: d) {
            homeOverride = p
        }
    }

    func loadHomeOverride(userID: String) {
        let key =
            "home.override.account." + TripStore.accountFileName(server: client.server.absoluteString, userID: userID)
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

    // MARK: Loading

    /// Starts the first load. After that the index keeps itself current, and this only tries again what is missing.
    func ensureLoaded() {
        guard state != .ready || !timeline.hasCompleteSnapshot else { return }
        load(tryingAgain: true)
    }

    /// For a page that needs the current library: a rebuild that is waiting for the timeline to be quiet starts now.
    func catchUp() {
        guard state == .ready, isBehind else { return }
        load()
    }

    /// Takes in the hearts and removals made in the app, for when the app goes to the background.
    func takeInEdits() async {
        guard state == .ready, timeline.hasCompleteSnapshot, builtRevision != timeline.revision else { return }
        load()
        await loadTask?.value
    }

    func cancel() {
        ended = true
        loadTask?.cancel()
        waiting?.cancel()
    }

    private func load(tryingAgain: Bool = false) {
        guard !ended, loadTask == nil else { return }
        waiting?.cancel()
        waiting = nil
        let isFirst = state != .ready
        if isFirst { state = .loading(0) }
        loadTask = Task {
            if tryingAgain, timeline.error != nil { await timeline.refreshOnce() }
            if !timeline.hasCompleteSnapshot {
                await timeline.loadAll { p in
                    Task { @MainActor in if case .loading = self.state { self.state = .loading(p) } }
                }
            }
            triedList = timeline.listedAt
            guard !ended else { return }
            await rebuild()
            guard !ended else { return }
            loadTask = nil
            if isFirst {
                state = .ready
                follow()
            } else {
                timelineChanged()
            }
        }
    }

    // MARK: Following the timeline

    /// The photos changed, or months are missing that a newer list from the server may bring.
    private var isBehind: Bool {
        !hasCurrentPhotos || (!timeline.hasCompleteSnapshot && triedList != timeline.listedAt)
    }

    private func follow() {
        guard !ended else { return }
        withObservationTracking {
            _ = (timeline.serverRevision, timeline.hasCompleteSnapshot, timeline.listedAt)
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        timelineChanged()
    }

    private func timelineChanged() {
        if hasCurrentPhotos, timeline.hasCompleteSnapshot, !hasCompleteTimeline {
            // What was out of date came back the same.
            hasCompleteTimeline = true
        }
        guard isBehind else {
            firstChange = nil
            return
        }
        let now = timer.now()
        let isNews = noticedRevision != timeline.serverRevision || firstChange == nil
        noticedRevision = timeline.serverRevision
        let first = firstChange ?? now
        firstChange = first
        // A rebuild that is running looks again when it is done.
        guard loadTask == nil else { return }
        // Pages have been waiting for the rest of the library.
        if !hasCompleteTimeline, timeline.hasCompleteSnapshot { return load() }
        guard isNews || waiting == nil else { return }
        waiting?.cancel()
        let delay = RebuildTiming.delay(firstChange: first, now: now)
        waiting = Task { [timer] in
            do { try await timer.sleep(delay) } catch { return }
            guard !Task.isCancelled else { return }
            waiting = nil
            if isBehind { load() }
        }
    }

    // MARK: Building

    private func rebuild() async {
        let serverRevision = timeline.serverRevision
        let revision = timeline.revision
        let isComplete = timeline.hasCompleteSnapshot
        let isFirst = builtServerRevision < 0
        firstChange = nil
        let result = await Self.derive(timeline.loadedMonths, unlessSameAs: isFirst ? nil : assets)
        guard !ended else { return }
        if let result {
            assets = result.assets
            geotagged = result.geotagged
            detectedHome = result.home
            homeCandidates = result.candidates
            cityCounts = result.cities
            // Only hearts and removals made here: everyone has them already.
            if serverRevision != builtServerRevision { self.revision += 1 }
        }
        hasCompleteTimeline = isComplete
        builtServerRevision = serverRevision
        builtRevision = revision
    }

    private struct Derived: Sendable {
        let assets: [Asset]
        let geotagged: [Asset]
        let home: GeoPoint?
        let candidates: [HomeLocator.Candidate]
        let cities: [(city: String, count: Int)]
    }

    /// Nil when the photos are the same as before.
    @concurrent nonisolated private static func derive(_ months: [[Asset]], unlessSameAs before: [Asset]?) async
        -> Derived?
    {
        let all = LibraryOrder.newestFirst(months)
        guard all != before else { return nil }
        let geo = all.filter { $0.coordinate != nil }
        let candidates = HomeLocator.candidates(geo)
        let detected = candidates.first?.point
        var cities: [String: Int] = [:]
        for a in all { if let c = a.city { cities[c, default: 0] += 1 } }
        let ranked = cities.sorted { $0.value > $1.value }.map { (city: $0.key, count: $0.value) }
        return Derived(assets: all, geotagged: geo, home: detected, candidates: candidates, cities: ranked)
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

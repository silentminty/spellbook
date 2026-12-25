import SwiftUI
import CryptoKit

/// One month of the timeline. A class so each grid section observes only its own bucket.
@Observable final class TimelineBucket: Identifiable {
    let id: String          // Immich `timeBucket` string
    let date: Date          // first day of the month (local clock)
    var count: Int { didSet { version &+= 1 } }
    var assets: [Asset]? { didSet { version &+= 1 } }
    /// Changes whenever `count` or `assets` do, so derived layouts can tell which buckets to rebuild.
    @ObservationIgnored private(set) var version = 0
    var isLoading = false
    var failed = false
    /// The loaded assets may be out of date. They stay on screen until the new ones arrive.
    @ObservationIgnored fileprivate(set) var needsFetch = false
    /// The server's count when it differs from the loaded assets; becomes `count` together with the new assets.
    @ObservationIgnored fileprivate var pendingCount: Int?
    /// Bumped by local edits and count changes, so a load that started earlier isn't used.
    @ObservationIgnored fileprivate var edits = 0

    init(id: String, date: Date, count: Int) {
        self.id = id
        self.date = date
        self.count = count
    }

    var year: Int { LocalClock.year(date) }
}

/// Disk cache for bucket JSON, keyed by bucket + asset count.
nonisolated struct BucketDiskCache: Sendable {
    let dir: URL

    init(server: URL, name: String) {
        let digest = SHA256.hash(data: Data(server.absoluteString.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "timeline/\(digest)/\(name)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private struct Entry: Codable { let count: Int; let assets: [Asset] }

    private func file(_ bucket: String) -> URL {
        dir.appending(path: bucket.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "/", with: "-") + ".json")
    }

    func read(_ bucket: String, count: Int) -> [Asset]? {
        guard let data = try? Data(contentsOf: file(bucket)),
              let e = try? JSONDecoder().decode(Entry.self, from: data), e.count == count else { return nil }
        return e.assets
    }

    func write(_ bucket: String, count: Int, assets: [Asset]) {
        guard let data = try? JSONEncoder().encode(Entry(count: count, assets: assets)) else { return }
        try? data.write(to: file(bucket), options: .atomic)
    }

    func readList() -> [TimeBucketDTO]? {
        guard let data = try? Data(contentsOf: dir.appending(path: "_buckets.json")) else { return nil }
        return try? JSONDecoder().decode([TimeBucketDTO].self, from: data)
    }

    func writeList(_ list: [TimeBucketDTO]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: dir.appending(path: "_buckets.json"), options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
}

/// Where a timeline comes from: the server, or a stand-in in tests.
nonisolated protocol TimelineSource: Sendable {
    func timelineMonths(trashed: Bool) async throws -> [TimeBucketDTO]
    func timelineAssets(in month: String, trashed: Bool) async throws -> [Asset]
}

extension ImmichClient: TimelineSource {
    func timelineMonths(trashed: Bool) async throws -> [TimeBucketDTO] { try await timeBuckets(trashed: trashed) }

    @concurrent nonisolated func timelineAssets(in month: String, trashed: Bool) async throws -> [Asset] {
        TimelineAdapter.assets(from: try await timeBucket(month, trashed: trashed))
    }
}

/// Timeline buckets (newest first) with lazy per-bucket loading.
@Observable final class TimelineStore {
    private(set) var buckets: [TimelineBucket] = []
    private(set) var isLoadingList = false
    private(set) var listLoaded = false
    private var hasServerList = false
    /// When the server was asked for the current list. Photos added after this can be missing here.
    private(set) var listedAt: Date?
    var error: String?
    /// Bumps whenever loaded assets change (for derived views that need a cheap change signal).
    private(set) var revision = 0

    let trashed: Bool
    private let source: any TimelineSource
    private let cache: BucketDiskCache
    /// Waits between automatic retries of a failed refresh.
    private let retryDelays: [Duration]
    private var byID: [String: TimelineBucket] = [:]
    private var inflight: [String: Task<Void, Never>] = [:]
    private var warmTask: Task<Void, Never>?
    /// The newest months' disk read; the server's list waits for it so Home always has something to show.
    private var newestWarmTask: Task<Void, Never>?
    private var listTask: Task<Bool, Never>?
    private var attemptTask: Task<Bool, Never>?
    private var retryTask: Task<Bool, Never>?
    private var newestWanted = false
    private var edits = 0
    private var openEdits = 0

    convenience init(client: ImmichClient, trashed: Bool = false) {
        self.init(source: client, cache: BucketDiskCache(server: client.server, name: trashed ? "trash" : "main"), trashed: trashed)
    }

    init(source: any TimelineSource, cache: BucketDiskCache, trashed: Bool = false,
         retryDelays: [Duration] = [.seconds(2), .seconds(5), .seconds(15)]) {
        self.source = source
        self.cache = cache
        self.trashed = trashed
        self.retryDelays = retryDelays
        if !trashed, let cached = cache.readList() {
            apply(cached, fromCache: true)
            let newest = Task { await warm(Array(buckets.prefix(2))) }
            newestWarmTask = newest
            warmTask = Task {
                await newest.value
                await warmFromDisk()
            }
        }
    }

    /// Month colors are cached next to the bucket JSON.
    var paletteCache: MonthPaletteCache { MonthPaletteCache(buckets: cache) }

    var totalCount: Int { buckets.reduce(0) { $0 + $1.count } }
    var newest: Date? { buckets.first?.date }
    var oldest: Date? { buckets.last?.date }

    /// Loaded assets, newest first.
    var loadedAssets: [Asset] { buckets.flatMap { $0.assets ?? [] } }

    /// The same photos month by month, without building one long array.
    var loadedMonths: [[Asset]] { buckets.compactMap(\.assets) }

    /// A partial library can't establish that an asset has been deleted on the server.
    var hasCompleteSnapshot: Bool {
        hasServerList && error == nil && buckets.allSatisfy { $0.assets != nil && !$0.needsFetch && !$0.failed }
    }

    func bucket(_ id: String) -> TimelineBucket? { byID[id] }
    func index(of id: String) -> Int? { buckets.firstIndex { $0.id == id } }

    // MARK: Loading

    /// Loads the list of months. Callers that arrive while it loads share the same request.
    @discardableResult func loadList() async -> Bool {
        if let listTask { return await listTask.value }
        isLoadingList = true
        let task = Task { await fetchList() }
        listTask = task
        let ok = await task.value
        return ok
    }

    private func fetchList() async -> Bool {
        defer {
            listTask = nil
            isLoadingList = false
            listLoaded = true
        }
        do {
            while true {
                await editsFinished()
                let started = edits, asked = Date()
                let list = try await source.timelineMonths(trashed: trashed)
                await editsFinished()
                await newestWarmTask?.value
                // A photo was deleted, restored or changed meanwhile: this list may predate that.
                guard edits == started else { continue }
                if !trashed { cache.writeList(list) }
                apply(list, fromCache: false)
                hasServerList = true
                listedAt = asked
                error = nil
                return true
            }
        } catch ImmichError.canceled {
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        return false
    }

    private func apply(_ list: [TimeBucketDTO], fromCache: Bool) {
        var next: [TimelineBucket] = []
        var changed = false
        for dto in list where dto.count > 0 {
            if let existing = byID[dto.timeBucket] {
                if (existing.pendingCount ?? existing.count) != dto.count {
                    existing.edits += 1
                    if existing.assets == nil {
                        existing.count = dto.count
                        changed = true
                    } else {
                        existing.pendingCount = dto.count
                        existing.needsFetch = true
                    }
                }
                next.append(existing)
            } else {
                let date = ImmichCoding.parseDate(dto.timeBucket) ?? .distantPast
                next.append(TimelineBucket(id: dto.timeBucket, date: LocalClock.startOfMonth(date), count: dto.count))
            }
        }
        next.sort { $0.date > $1.date }
        byID = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if !next.elementsEqual(buckets, by: ===) {
            buckets = next
            changed = true
        }
        if changed || (!fromCache && !listLoaded) { revision += 1 }
    }

    // MARK: Refreshing

    /// Checks the server for changes, trying again a few times if that fails. A new call replaces a waiting retry.
    /// `reloadNewest` also reloads the newest month when its count is the same (one photo deleted, another added).
    @discardableResult func refresh(reloadNewest: Bool = false) async -> Bool {
        retryTask?.cancel()
        let delays = retryDelays
        let task = Task {
            if await refreshOnce(reloadNewest: reloadNewest) { return true }
            for delay in delays {
                do { try await Task.sleep(for: delay) } catch { return false }
                if await refreshOnce() { return true }
            }
            return false
        }
        retryTask = task
        return await task.value
    }

    /// One check, without retries. Shares a check that is already running.
    @discardableResult func refreshOnce(reloadNewest: Bool = false) async -> Bool {
        if reloadNewest { newestWanted = true }
        var ok: Bool
        repeat {
            if let attemptTask {
                ok = await attemptTask.value
            } else {
                let task = Task {
                    defer { attemptTask = nil }
                    return await attemptRefresh()
                }
                attemptTask = task
                ok = await task.value
            }
        } while ok && newestWanted
        return ok
    }

    func stopRefreshing() { retryTask?.cancel() }

    private func attemptRefresh() async -> Bool {
        guard await loadList() else { return false }
        if newestWanted {
            newestWanted = false
            buckets.first?.needsFetch = true
        }
        // The newest two are what Home shows; the rest load when something needs them.
        func outdated() -> [TimelineBucket] {
            buckets.enumerated().filter { $0.element.needsFetch || ($0.offset < 2 && $0.element.assets == nil) }.map(\.element)
        }
        await load(outdated())
        return outdated().isEmpty
    }

    /// Runs a change on the server. Lists and months read meanwhile could show the state before it, so they are read again.
    @discardableResult func whileEditing<T>(_ change: () async throws -> T) async rethrows -> T {
        openEdits += 1
        defer {
            openEdits -= 1
            edits += 1
        }
        return try await change()
    }

    private func editsFinished() async {
        while openEdits > 0 { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private func edited(_ bucket: TimelineBucket) {
        edits += 1
        bucket.edits += 1
    }

    // MARK: Months

    /// Loads one bucket's assets (from disk if the count still matches), without blocking the main thread.
    /// Assets that are only out of date stay until the new ones arrive.
    func ensureLoaded(_ bucket: TimelineBucket) {
        guard bucket.assets == nil || bucket.needsFetch, inflight[bucket.id] == nil else { return }
        bucket.isLoading = true
        let id = bucket.id
        inflight[id] = Task {
            let current = await loadAssets(of: bucket)
            inflight[id] = nil
            bucket.isLoading = false
            // The bucket changed while it was loading.
            if !current, let latest = byID[id], latest.count > 0 { ensureLoaded(latest) }
        }
    }

    /// Returns false when the bucket changed meanwhile and has to load again.
    private func loadAssets(of bucket: TimelineBucket) async -> Bool {
        let id = bucket.id
        if bucket.assets == nil {
            let count = bucket.count
            let cached = await Self.readCached(cache, [(id, count)]).first?.1
            guard byID[id] === bucket else { return false }
            if let cached, bucket.assets == nil, bucket.count == count {
                bucket.assets = cached
                bucket.failed = false
                revision += 1
            }
            if bucket.assets != nil, !bucket.needsFetch { return true }
        }
        await editsFinished()
        let started = bucket.edits, storeEdits = edits
        do {
            let assets = try await source.timelineAssets(in: id, trashed: trashed)
            await editsFinished()
            guard byID[id] === bucket, bucket.edits == started, edits == storeEdits else { return false }
            let count = bucket.pendingCount ?? bucket.count
            bucket.pendingCount = nil
            bucket.needsFetch = false
            bucket.failed = false
            guard bucket.assets != assets || bucket.count != count else { return true }
            cache.write(id, count: count, assets: assets)
            if bucket.count != count { bucket.count = count }
            bucket.assets = assets
            revision += 1
        } catch {
            guard byID[id] === bucket, bucket.edits == started else { return false }
            bucket.failed = true
        }
        return true
    }

    /// Reads the cached months in the background after launch, newest first and a few at a time,
    /// so features that read `buckets` right away (Home, places) have data without a network round trip
    /// and without decoding the whole library on the main thread.
    private func warmFromDisk() async {
        let pending = Array(buckets.dropFirst(2))
        let chunk = 12
        var start = 0
        while start < pending.count, !Task.isCancelled {
            await warm(Array(pending[start..<min(start + chunk, pending.count)]))
            start += chunk
        }
    }

    private func warm(_ slice: [TimelineBucket]) async {
        let read = await Self.readCached(cache, slice.map { ($0.id, $0.count) })
        var any = false
        for (id, assets) in read {
            guard let assets, let b = byID[id], b.assets == nil, b.count == assets.count else { continue }
            b.assets = assets
            any = true
        }
        if any { revision += 1 }
    }

    @concurrent nonisolated private static func readCached(_ cache: BucketDiskCache, _ items: [(id: String, count: Int)]) async -> [(String, [Asset]?)] {
        items.map { ($0.id, cache.read($0.id, count: $0.count)) }
    }

    func ensureLoaded(around index: Int, radius: Int = 2) {
        guard !buckets.isEmpty else { return }
        let lo = max(0, index - radius), hi = min(buckets.count - 1, index + radius)
        for i in lo...hi { ensureLoaded(buckets[i]) }
    }

    func load(_ bucket: TimelineBucket) async {
        ensureLoaded(bucket)
        if let t = inflight[bucket.id] { await t.value }
    }

    /// Loads every bucket (4 at a time). Used by derived features (places, trips).
    func loadAll(progress: ((Double) -> Void)? = nil) async {
        if !listLoaded { await loadList() }
        await load(buckets, progress: progress)
    }

    private func load(_ all: [TimelineBucket], progress: ((Double) -> Void)? = nil) async {
        var done = 0
        await withTaskGroup(of: Void.self) { group in
            var it = all.makeIterator()
            for _ in 0..<4 {
                guard let b = it.next() else { break }
                group.addTask { await self.load(b) }
            }
            for await _ in group {
                done += 1
                progress?(Double(done) / Double(max(1, all.count)))
                if let b = it.next() { group.addTask { await self.load(b) } }
            }
        }
    }

    // MARK: Lookup

    func bucket(containing assetID: String) -> TimelineBucket? {
        buckets.first { $0.assets?.contains { $0.id == assetID } == true }
    }

    func asset(_ id: String) -> Asset? {
        for b in buckets { if let a = b.assets?.first(where: { $0.id == id }) { return a } }
        return nil
    }

    // MARK: Optimistic mutations

    struct RemovalSnapshot { let entries: [(bucket: TimelineBucket, assets: [Asset], count: Int)] }

    /// Removes assets locally; returns a snapshot for rollback.
    @discardableResult func remove(_ ids: Set<String>) -> RemovalSnapshot {
        var entries: [(TimelineBucket, [Asset], Int)] = []
        for b in buckets {
            guard let assets = b.assets, assets.contains(where: { ids.contains($0.id) }) else { continue }
            entries.append((b, assets, b.count))
            edited(b)
            b.pendingCount = nil
            let kept = assets.filter { !ids.contains($0.id) }
            b.assets = kept
            b.count = kept.count
            cache.write(b.id, count: b.count, assets: kept)
        }
        let empties = buckets.filter { $0.count == 0 }
        if !empties.isEmpty { buckets.removeAll { $0.count == 0 } }
        revision += 1
        return RemovalSnapshot(entries: entries)
    }

    func rollback(_ snap: RemovalSnapshot) {
        for e in snap.entries {
            edited(e.bucket)
            e.bucket.pendingCount = nil
            e.bucket.assets = e.assets
            e.bucket.count = e.count
            cache.write(e.bucket.id, count: e.count, assets: e.assets)
            if !buckets.contains(where: { $0 === e.bucket }) {
                buckets.removeAll { $0.id == e.bucket.id }
                buckets.append(e.bucket)
                byID[e.bucket.id] = e.bucket
            }
        }
        buckets.sort { $0.date > $1.date }
        revision += 1
    }

    func updateAsset(_ id: String, _ change: (inout Asset) -> Void) {
        for b in buckets {
            guard var assets = b.assets, let i = assets.firstIndex(where: { $0.id == id }) else { continue }
            change(&assets[i])
            edited(b)
            b.assets = assets
            cache.write(b.id, count: b.count, assets: assets)
            revision += 1
            return
        }
    }

    /// Forces a full reload (after restores, empties).
    func invalidate() async {
        warmTask?.cancel()
        edits += 1
        cache.clear()
        for b in buckets { b.assets = nil }
        byID = [:]
        buckets = []
        await loadList()
    }
}

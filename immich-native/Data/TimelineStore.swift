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

/// Timeline buckets (newest first) with lazy per-bucket loading.
@Observable final class TimelineStore {
    private(set) var buckets: [TimelineBucket] = []
    private(set) var isLoadingList = false
    private(set) var listLoaded = false
    var error: String?
    /// Bumps whenever loaded assets change (for derived views that need a cheap change signal).
    private(set) var revision = 0

    let trashed: Bool
    private let client: ImmichClient
    private let cache: BucketDiskCache
    private var byID: [String: TimelineBucket] = [:]
    private var inflight: [String: Task<Void, Never>] = [:]
    private var warmTask: Task<Void, Never>?

    init(client: ImmichClient, trashed: Bool = false) {
        self.client = client
        self.trashed = trashed
        cache = BucketDiskCache(server: client.server, name: trashed ? "trash" : "main")
        if !trashed, let cached = cache.readList() {
            apply(cached, fromCache: true)
            warmTask = Task { await warmFromDisk() }
        }
    }

    /// Month colors are cached next to the bucket JSON.
    var paletteCache: MonthPaletteCache { MonthPaletteCache(buckets: cache) }

    var totalCount: Int { buckets.reduce(0) { $0 + $1.count } }
    var newest: Date? { buckets.first?.date }
    var oldest: Date? { buckets.last?.date }

    /// Loaded assets, newest first.
    var loadedAssets: [Asset] { buckets.flatMap { $0.assets ?? [] } }

    func bucket(_ id: String) -> TimelineBucket? { byID[id] }
    func index(of id: String) -> Int? { buckets.firstIndex { $0.id == id } }

    // MARK: Loading

    func loadList() async {
        guard !isLoadingList else { return }
        isLoadingList = true
        defer { isLoadingList = false }
        do {
            let list = try await client.timeBuckets(trashed: trashed)
            if !trashed { cache.writeList(list) }
            apply(list, fromCache: false)
            error = nil
        } catch ImmichError.canceled {
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        listLoaded = true
    }

    private func apply(_ list: [TimeBucketDTO], fromCache: Bool) {
        var next: [TimelineBucket] = []
        var changed = false
        for dto in list where dto.count > 0 {
            if let existing = byID[dto.timeBucket] {
                if existing.count != dto.count {
                    existing.count = dto.count
                    // Stale: reload if it was loaded.
                    if existing.assets != nil { existing.assets = nil; changed = true }
                }
                next.append(existing)
            } else {
                let date = ImmichCoding.parseDate(dto.timeBucket) ?? .distantPast
                next.append(TimelineBucket(id: dto.timeBucket, date: LocalClock.startOfMonth(date), count: dto.count))
            }
        }
        next.sort { $0.date > $1.date }
        byID = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        buckets = next
        if changed || !fromCache { revision += 1 }
    }

    /// Loads one bucket's assets (from disk if the count still matches), without blocking the main thread.
    func ensureLoaded(_ bucket: TimelineBucket) {
        guard bucket.assets == nil, inflight[bucket.id] == nil else { return }
        bucket.isLoading = true
        let id = bucket.id, count = bucket.count, client = self.client, cache = self.cache, trashed = self.trashed
        inflight[id] = Task {
            defer {
                inflight[id] = nil
                bucket.isLoading = false
                // A list refresh can invalidate the bucket while its earlier load is in flight.
                if let current = byID[id], current.count > 0, current !== bucket || current.count != count {
                    ensureLoaded(current)
                }
            }
            if let cached = await Self.readCached(cache, [(id, count)]).first?.1,
               byID[id] === bucket, bucket.assets == nil, bucket.count == count {
                bucket.assets = cached
                bucket.failed = false
                revision += 1
                return
            }
            guard byID[id] === bucket, bucket.count == count else { return }
            do {
                let assets = try await Self.fetch(client: client, bucket: id, trashed: trashed)
                guard byID[id] === bucket, bucket.count == count else { return }
                cache.write(id, count: count, assets: assets)
                bucket.assets = assets
                bucket.failed = false
                revision += 1
            } catch {
                if byID[id] === bucket, bucket.count == count { bucket.failed = true }
            }
        }
    }

    /// Reads the cached months in the background after launch, newest first and a few at a time,
    /// so features that read `buckets` right away (Home, places) have data without a network round trip
    /// and without decoding the whole library on the main thread.
    private func warmFromDisk() async {
        let pending = buckets.map { ($0.id, $0.count) }
        let chunk = 12
        var start = 0
        while start < pending.count, !Task.isCancelled {
            let slice = Array(pending[start..<min(start + chunk, pending.count)])
            start += chunk
            let read = await Self.readCached(cache, slice)
            var any = false
            for (id, assets) in read {
                guard let assets, let b = byID[id], b.assets == nil, b.count == assets.count else { continue }
                b.assets = assets
                any = true
            }
            if any { revision += 1 }
        }
    }

    @concurrent nonisolated private static func readCached(_ cache: BucketDiskCache, _ items: [(id: String, count: Int)]) async -> [(String, [Asset]?)] {
        items.map { ($0.id, cache.read($0.id, count: $0.count)) }
    }

    @concurrent nonisolated private static func fetch(client: ImmichClient, bucket: String, trashed: Bool) async throws -> [Asset] {
        let dto = try await client.timeBucket(bucket, trashed: trashed)
        return TimelineAdapter.assets(from: dto)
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
        let all = buckets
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

    func refreshOnForeground() async { await loadList() }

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
            e.bucket.assets = e.assets
            e.bucket.count = e.count
            cache.write(e.bucket.id, count: e.count, assets: e.assets)
            if !buckets.contains(where: { $0 === e.bucket }) {
                buckets.append(e.bucket)
            }
        }
        buckets.sort { $0.date > $1.date }
        revision += 1
    }

    func updateAsset(_ id: String, _ change: (inout Asset) -> Void) {
        for b in buckets {
            guard var assets = b.assets, let i = assets.firstIndex(where: { $0.id == id }) else { continue }
            change(&assets[i])
            b.assets = assets
            cache.write(b.id, count: b.count, assets: assets)
            revision += 1
            return
        }
    }

    /// Forces a full reload (after restores, empties).
    func invalidate() async {
        warmTask?.cancel()
        cache.clear()
        for b in buckets { b.assets = nil }
        byID = [:]
        buckets = []
        await loadList()
    }
}

import SwiftUI
import CryptoKit

/// One month of the timeline. A class so each grid section observes only its own bucket.
@Observable final class TimelineBucket: Identifiable {
    let id: String  // Immich `timeBucket` string
    let date: Date  // first day of the month (local clock)
    var count: Int { didSet { version &+= 1 } }
    var assets: [Asset]? {
        didSet {
            version &+= 1
            layPhonePhotos()
        }
    }
    /// This month's photos that are only on this phone. They never become part of `assets` or `count`, so the saved
    /// months and the spells know only what the server has.
    fileprivate(set) var phonePhotos: [PhonePhoto] = [] {
        didSet {
            version &+= 1
            layPhonePhotos()
        }
    }
    /// What the pages show: `assets` with the phone's photos among them.
    private(set) var shown: [Asset]?
    private var phoneCount = 0
    var shownCount: Int { count + phoneCount }
    /// Changes whenever `count` or `assets` do, so derived layouts can tell which buckets to rebuild.
    @ObservationIgnored private(set) var version = 0
    var isLoading = false
    var failed = false
    /// The loaded assets may be out of date. They stay on screen until the new ones arrive.
    fileprivate(set) var needsFetch = false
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

    private func layPhonePhotos() {
        shown = assets.map { PhonePhoto.merge(phonePhotos, into: $0) }
        phoneCount = (shown?.count ?? 0) - (assets?.count ?? 0)
    }

    /// Where each photo is in `assets`. It came with them and is only right for `version`.
    @ObservationIgnored private var positions: (version: Int, of: [String: Int])?

    fileprivate func show(_ month: MonthPhotos) {
        assets = month.assets
        positions = (version, month.positions)
    }

    /// Where a photo is in `assets`. Only a month that was edited since it loaded is searched photo by photo.
    func position(of assetID: String) -> Int? {
        guard let assets else { return nil }
        if let positions, positions.version == version { return positions.of[assetID] }
        return assets.firstIndex { $0.id == assetID }
    }
}

/// A month's photos and where each of them is, put together in the background.
nonisolated struct MonthPhotos: Sendable {
    let assets: [Asset]
    let positions: [String: Int]

    init(_ assets: [Asset]) {
        self.assets = assets
        positions = Dictionary(assets.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    @concurrent static func from(_ assets: [Asset]) async -> MonthPhotos { MonthPhotos(assets) }
}

/// Disk cache for bucket JSON, keyed by bucket + asset count. Only the small files needed at launch are read right away;
/// everything else happens in the background, in order (`SavedFiles`).
struct BucketDiskCache {
    let dir: URL
    private let files: SavedFiles
    /// Tests count the reads with it.
    var onRead: ([String]) -> Void = { _ in }

    init(server: URL, name: String) {
        let digest = SHA256.hash(data: Data(server.absoluteString.utf8)).prefix(6).map { String(format: "%02x", $0) }
            .joined()
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "timeline/\(digest)/\(name)", directoryHint: .isDirectory)
        files = .at(dir)
    }

    private nonisolated struct Entry: Codable, Sendable { let count: Int; let assets: [Asset] }

    private static let list = "_buckets.json"
    private static let outdated = "_outdated.json"

    private func name(_ bucket: String) -> String {
        bucket.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "/", with: "-") + ".json"
    }

    /// The saved months whose count still matches, by bucket.
    func read(_ months: [(id: String, count: Int)]) async -> [String: MonthPhotos] {
        let wanted = months.map { (id: $0.id, count: $0.count, name: name($0.id)) }
        onRead(wanted.map(\.id))
        await files.written(wanted.map(\.name))
        return await Self.readTogether(wanted, in: dir)
    }

    private typealias Wanted = (id: String, count: Int, name: String)

    /// Up to four at a time.
    @concurrent nonisolated private static func readTogether(_ wanted: [Wanted], in dir: URL) async -> [String:
        MonthPhotos]
    {
        let parts = min(4, wanted.count)
        return await withTaskGroup(of: [String: MonthPhotos].self) { group in
            for part in 0..<parts {
                let share = stride(from: part, to: wanted.count, by: parts).map { wanted[$0] }
                group.addTask { read(share, in: dir) }
            }
            var read: [String: MonthPhotos] = [:]
            for await some in group { read.merge(some, uniquingKeysWith: { first, _ in first }) }
            return read
        }
    }

    nonisolated private static func read(_ months: [Wanted], in dir: URL) -> [String: MonthPhotos] {
        var read: [String: MonthPhotos] = [:]
        for month in months {
            guard let entry = SavedFiles.decode(Entry.self, from: dir.appending(path: month.name)),
                entry.count == month.count
            else { continue }
            read[month.id] = MonthPhotos(entry.assets)
        }
        return read
    }

    func write(_ bucket: String, count: Int, assets: [Asset]) {
        files.write(Entry(count: count, assets: assets), to: name(bucket))
    }

    func readList() -> [TimeBucketDTO]? {
        SavedFiles.decode([TimeBucketDTO].self, from: dir.appending(path: Self.list))
    }
    func writeList(_ list: [TimeBucketDTO]) { files.write(list, to: Self.list) }

    /// Months whose saved photos may be wrong although their count matches.
    func readOutdated() -> Set<String> {
        SavedFiles.decode(Set<String>.self, from: dir.appending(path: Self.outdated)) ?? []
    }
    func writeOutdated(_ months: Set<String>) { files.write(months, to: Self.outdated) }

    func clear() { files.clear() }
    func finishSaving() async { await files.finish() }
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
    /// Like `revision`, but hearts and removals made in the app don't raise it. For `LibraryIndex`: the pages that use
    /// it lay those over the photos. Putting removed photos back does raise it, because the index may be without them.
    private(set) var serverRevision = 0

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
    /// Reads of saved months, running or done, with the count they were for. Each month is read once.
    @ObservationIgnored private var reads: [String: (count: Int, task: Task<Void, Never>)] = [:]
    /// Months to fetch again even if their count stays the same. Saved, so that quitting before that doesn't forget them.
    @ObservationIgnored private var marked: Set<String> = []

    convenience init(client: ImmichClient, trashed: Bool = false) {
        self.init(
            source: client, cache: BucketDiskCache(server: client.server, name: trashed ? "trash" : "main"),
            trashed: trashed)
    }

    init(
        source: any TimelineSource, cache: BucketDiskCache, trashed: Bool = false,
        retryDelays: [Duration] = [.seconds(2), .seconds(5), .seconds(15)]
    ) {
        self.source = source
        self.cache = cache
        self.trashed = trashed
        self.retryDelays = retryDelays
        if !trashed, let cached = cache.readList() {
            marked = cache.readOutdated()
            apply(cached, fromCache: true)
            let newest = Array(buckets.prefix(2))
            startReading(newest)
            newestWarmTask = Task { await readSaved(newest) }
            warmTask = Task {
                await readSaved(newest)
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

    func bucket(_ id: String) -> TimelineBucket? { byID[id] ?? phoneMonths.first { $0.id == id } }
    func index(of id: String) -> Int? { shownBuckets.firstIndex { $0.id == id } }

    // MARK: Photos only on this phone

    @ObservationIgnored private var phonePhotos: [PhonePhoto] = []
    /// Months the server has no photos of, but the phone does.
    private var phoneMonths: [TimelineBucket] = []

    /// The months the pages show, newest first. `buckets` are only the server's.
    var shownBuckets: [TimelineBucket] {
        phoneMonths.isEmpty ? buckets : (buckets + phoneMonths).sorted { $0.date > $1.date }
    }

    /// What the pages show, month by month, without building one long array.
    var shownMonths: [[Asset]] { shownBuckets.compactMap(\.shown) }

    /// Shows these photos among the server's. The library index and the spells don't hear of it.
    func showPhonePhotos(_ photos: [PhonePhoto]) {
        guard photos != phonePhotos else { return }
        phonePhotos = photos
        if placePhonePhotos() { revision += 1 }
    }

    /// Hands the phone's photos to their months. Returns whether anything changed.
    @discardableResult private func placePhonePhotos() -> Bool {
        var months = Dictionary(grouping: phonePhotos) { LocalClock.startOfMonth($0.asset.localDate) }
        var changed = false
        for bucket in buckets {
            let photos = months.removeValue(forKey: bucket.date) ?? []
            guard bucket.phonePhotos != photos else { continue }
            bucket.phonePhotos = photos
            changed = true
        }
        let extra = months.map { date, photos in
            let id = "phone-\(LocalClock.monthKey(date))"
            let bucket = phoneMonths.first { $0.id == id } ?? TimelineBucket(id: id, date: date, count: 0)
            if bucket.phonePhotos != photos {
                bucket.assets = []
                bucket.phonePhotos = photos
                changed = true
            }
            return bucket
        }
        if Set(extra.map(\.id)) != Set(phoneMonths.map(\.id)) {
            phoneMonths = extra
            changed = true
        }
        return changed
    }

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
                let bucket = TimelineBucket(id: dto.timeBucket, date: LocalClock.startOfMonth(date), count: dto.count)
                bucket.needsFetch = marked.contains(bucket.id)
                next.append(bucket)
            }
        }
        next.sort { $0.date > $1.date }
        byID = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if !next.elementsEqual(buckets, by: ===) {
            buckets = next
            changed = true
        }
        let placed = placePhonePhotos()
        if changed || (!fromCache && !listLoaded) { photosChanged() } else if placed { revision += 1 }
    }

    private func photosChanged() {
        revision += 1
        serverRevision += 1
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

    /// Fetches these months again, or every month, also if their count didn't change. What is loaded stays until the
    /// new photos arrive, on screen and on disk.
    func reload(_ months: Set<String>?) async {
        let months = months ?? Set(buckets.map(\.id))
        marked.formUnion(months)
        cache.writeOutdated(marked)
        for bucket in months.compactMap({ byID[$0] }) {
            edited(bucket)
            bucket.needsFetch = true
        }
        await refresh()
    }

    private func unmark(_ month: String) {
        if marked.remove(month) != nil { cache.writeOutdated(marked) }
    }

    /// Every edit so far is on disk.
    func finishSaving() async { await cache.finishSaving() }

    private func attemptRefresh() async -> Bool {
        guard await loadList() else { return false }
        if newestWanted {
            newestWanted = false
            buckets.first?.needsFetch = true
        }
        // The newest two are what Home shows; the rest load when something needs them.
        func outdated() -> [TimelineBucket] {
            buckets.enumerated().filter { $0.element.needsFetch || ($0.offset < 2 && $0.element.assets == nil) }.map(
                \.element)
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
            await readSaved([bucket])
            guard byID[id] === bucket else { return false }
        }
        if bucket.assets != nil, !bucket.needsFetch { return true }
        await editsFinished()
        let started = bucket.edits, storeEdits = edits
        do {
            let month = await MonthPhotos.from(try await source.timelineAssets(in: id, trashed: trashed))
            await editsFinished()
            guard byID[id] === bucket, bucket.edits == started, edits == storeEdits else { return false }
            let count = bucket.pendingCount ?? bucket.count
            bucket.pendingCount = nil
            bucket.needsFetch = false
            bucket.failed = false
            // After the month itself is handed over, so that a saved month without a mark is always right.
            defer { unmark(id) }
            guard bucket.assets != month.assets || bucket.count != count else { return true }
            cache.write(id, count: count, assets: month.assets)
            if bucket.count != count { bucket.count = count }
            bucket.show(month)
            photosChanged()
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
            await readSaved(Array(pending[start..<min(start + chunk, pending.count)]))
            start += chunk
        }
    }

    /// Shows the saved photos of these months. Months that are being read are waited for, not read again.
    private func readSaved(_ months: [TimelineBucket]) async {
        startReading(months)
        for task in Set(months.compactMap { reads[$0.id]?.task }) { await task.value }
    }

    private func startReading(_ months: [TimelineBucket]) {
        let wanted = months.filter { $0.assets == nil && reads[$0.id]?.count != $0.count }.map {
            (bucket: $0, count: $0.count)
        }
        guard !wanted.isEmpty else { return }
        let task = Task {
            let saved = await cache.read(wanted.map { ($0.bucket.id, $0.count) })
            var any = false
            for (bucket, count) in wanted {
                guard let month = saved[bucket.id], byID[bucket.id] === bucket,
                    bucket.assets == nil, bucket.count == count
                else { continue }
                bucket.show(month)
                bucket.failed = false
                any = true
            }
            if any { photosChanged() }
        }
        for (bucket, count) in wanted { reads[bucket.id] = (count, task) }
    }

    /// `index` counts in `shownBuckets`.
    func ensureLoaded(around index: Int, radius: Int = 2) {
        let months = shownBuckets
        let lo = max(0, index - radius), hi = min(months.count - 1, index + radius)
        guard lo <= hi else { return }
        for month in months[lo...hi] { ensureLoaded(month) }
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
        guard Asset.phoneIdentifier(in: assetID) == nil else {
            return shownBuckets.first { $0.phonePhotos.contains { $0.asset.id == assetID } }
        }
        return buckets.first { $0.position(of: assetID) != nil }
    }

    func asset(_ id: String) -> Asset? {
        if Asset.phoneIdentifier(in: id) != nil { return phonePhotos.first { $0.asset.id == id }?.asset }
        for bucket in buckets {
            if let position = bucket.position(of: id) { return bucket.assets?[position] }
        }
        return nil
    }

    /// The months of these photos, or nil if one of them isn't loaded.
    func months(of ids: Set<String>) -> Set<String>? {
        var missing = ids
        var months: Set<String> = []
        for bucket in buckets where !missing.isEmpty {
            for asset in bucket.assets ?? [] where missing.remove(asset.id) != nil { months.insert(bucket.id) }
        }
        return missing.isEmpty ? months : nil
    }

    /// Every month the server listed, loaded or not. Nil while that isn't known.
    var listedMonths: Set<String>? {
        hasServerList && error == nil && !isLoadingList ? Set(buckets.map(\.id)) : nil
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
        if !empties.isEmpty {
            buckets.removeAll { $0.count == 0 }
            placePhonePhotos()
        }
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
        placePhonePhotos()
        photosChanged()
    }

    /// Changes a photo here only, for a heart given or taken in the app.
    func updateAsset(_ id: String, _ change: (inout Asset) -> Void) {
        for b in buckets {
            guard let i = b.position(of: id), var assets = b.assets else { continue }
            change(&assets[i])
            edited(b)
            b.assets = assets
            cache.write(b.id, count: b.count, assets: assets)
            revision += 1
            return
        }
    }

    /// Drops everything and loads it again. For the Trash; the library uses `reload`, which keeps it on screen.
    func invalidate() async {
        warmTask?.cancel()
        edits += 1
        reads = [:]
        marked = []
        cache.clear()
        for b in buckets { b.assets = nil }
        byID = [:]
        buckets = []
        await loadList()
    }
}

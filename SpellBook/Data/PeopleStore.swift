import SwiftUI
import CryptoKit
import CoreGraphics

nonisolated struct PersonInfo: Identifiable, Hashable, Sendable, Codable {
    let id: String
    var name: String
    var birthDate: String?
    var assetCount: Int
    var displayName: String { name.isEmpty ? "Unnamed" : name }
}

/// People ranked by asset count (cached, refreshed hourly) and per-person
/// asset lists (paged metadata search, cached).
@Observable final class PeopleStore {
    private(set) var people: [PersonInfo] = []
    private(set) var isLoading = false
    private(set) var loaded = false
    var error: String?

    let recents: PeopleRecents
    private let client: ImmichClient
    private let dir: URL
    @ObservationIgnored private let files: SavedFiles
    private var lastRefresh: Date?
    private var directoryCounts: [String: Int] = [:]
    private var assetCache: [String: CachedAssets] = [:]
    private var inflight: [String: Task<CachedAssets, Error>] = [:]
    @ObservationIgnored private var reading: [String: Task<CachedAssets?, Never>] = [:]
    @ObservationIgnored private var faces: FacePositions!
    /// Kept once granted, so that a page doesn't check again for every few photos.
    @ObservationIgnored private var facesGranted = false
    /// Where the named people are in photos Daydream showed: photo id, then person id.
    @ObservationIgnored private var photoFaces: [String: [String: CGRect]]?
    private var anyOfCache: (key: [String], date: Date, ids: Set<String>)?

    init(client: ImmichClient) {
        self.client = client
        recents = PeopleRecents(server: client.server)
        let digest = SHA256.hash(data: Data(client.server.absoluteString.utf8)).prefix(6).map {
            String(format: "%02x", $0)
        }.joined()
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(
            path: "people/\(digest)", directoryHint: .isDirectory)
        files = .at(dir)
        faces = FacePositions(
            folder: dir, isAllowed: { [weak self] in await self?.canReadFaces() ?? false },
            ask: { try await client.faces(assetId: $0) })
        if let cached = SavedFiles.decode(CachedPeople.self, from: dir.appending(path: Self.peopleFile)) {
            people = cached.people
            lastRefresh = cached.date
            loaded = true
        }
    }

    private static let peopleFile = "people.json"
    private nonisolated struct CachedPeople: Codable, Sendable { let date: Date; let people: [PersonInfo] }

    /// Named people first (they're what the picker and chips need), then by count.
    var ranked: [PersonInfo] { people }
    var named: [PersonInfo] { people.filter { !$0.name.isEmpty } }
    var top4: [PersonInfo] { Array(people.prefix(4)) }

    func person(_ id: String) -> PersonInfo? { people.first { $0.id == id } }

    func ensureLoaded() async {
        if loaded, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 3600 { return }
        await load()
    }

    func refreshIfStale() async { await ensureLoaded() }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            var all: [PersonDTO] = []
            var page = 1
            while true {
                let r = try await client.people(page: page, size: 500)
                all.append(contentsOf: r.people.filter { $0.isHidden != true })
                if r.hasNextPage != true || r.people.isEmpty || page > 20 { break }
                page += 1
            }
            // Statistics for the first ~80 (server order already favors named/frequent).
            let counts = await Self.counts(all.prefix(80).map(\.id), client: client)
            directoryCounts = counts
            let infos = all.map {
                PersonInfo(id: $0.id, name: $0.name, birthDate: $0.birthDate, assetCount: counts[$0.id] ?? 0)
            }
            people = infos.sorted {
                if $0.assetCount != $1.assetCount { return $0.assetCount > $1.assetCount }
                return !$0.name.isEmpty && $1.name.isEmpty
            }
            lastRefresh = Date()
            loaded = true
            error = nil
            files.write(CachedPeople(date: Date(), people: people), to: Self.peopleFile)
        } catch {
            self.error = AssetActions.describe(error)
        }
    }

    /// The directory fills in counts beyond the initial shortlist on demand.
    /// Opening one person's timeline never waits for statistics for everyone else.
    func directoryPeople() async -> [PersonInfo] {
        let people = named
        let refresh = lastRefresh
        let missing = people.filter { $0.assetCount == 0 && directoryCounts[$0.id] == nil }.map(\.id)
        let counts = await Self.counts(missing, client: client)
        guard !Task.isCancelled, refresh == lastRefresh else { return people }
        directoryCounts.merge(counts, uniquingKeysWith: { _, newest in newest })
        return people.map {
            var person = $0
            person.assetCount = directoryCounts[person.id] ?? person.assetCount
            return person
        }.sorted { $0.assetCount > $1.assetCount }
    }

    nonisolated private static func counts(_ ids: [String], client: ImmichClient) async -> [String: Int] {
        await withTaskGroup(of: (String, Int)?.self) { group in
            var ids = ids.makeIterator()
            func enqueue() {
                guard !Task.isCancelled, let id = ids.next() else { return }
                group.addTask { await count(id, client) }
            }
            for _ in 0..<6 { enqueue() }
            var counts: [String: Int] = [:]
            for await result in group {
                if let (id, count) = result { counts[id] = count }
                enqueue()
            }
            return counts
        }
    }

    nonisolated private static func count(_ id: String, _ client: ImmichClient) async -> (String, Int)? {
        guard let n = try? await client.personStatistics(id) else { return nil }
        return (id, n)
    }

    /// The ids of every photo with at least one of these people, from one paged metadata search
    /// (`personIds.any`). Cached in memory for an hour.
    func photoIDs(withAnyOf personIDs: [String]) async throws -> Set<String> {
        let key = personIDs.sorted()
        guard !key.isEmpty else { return [] }
        if let hit = anyOfCache, hit.key == key, Date().timeIntervalSince(hit.date) < 3600 { return hit.ids }
        var filter = SearchFilterDTO()
        filter.personIds = .init(any: key)
        filter.type = .init(eq: "IMAGE")
        let dtos = try await client.metadataSearchAll(filter: filter, limit: .max)
        let ids = Set(dtos.map(\.id))
        anyOfCache = (key, Date(), ids)
        return ids
    }

    /// Every asset with this person, oldest first (local time). Cached in memory and on disk.
    func assets(for personId: String) async throws -> [Asset] {
        await Self.photos(try await loadAssets(for: personId).entries)
    }

    @concurrent nonisolated private static func photos(_ entries: [PersonAsset]) async -> [Asset] {
        entries.map(\.asset)
    }

    /// The person's photos as the list has them, without looking for face positions.
    /// `maxAge` accepts an older saved list than the usual hour, to spare the server a full search.
    func knownTimelineAssets(for personId: String, maxAge: TimeInterval = 3600) async throws -> [PersonAsset] {
        try await loadAssets(for: personId, maxAge: maxAge).entries
    }

    /// A person's photos with the face positions known when they were put together.
    nonisolated struct TimelineAssets: Sendable {
        let entries: [PersonAsset]
        /// How many photos the server was asked about by then (see `faceCount`).
        let faceCount: Int
        /// Some of the photos in `keeping` have a newer position that isn't in `entries`.
        let withheld: Bool
    }

    /// The person's photos with every face position known so far. It asks for none; `lookUpFaces` does.
    /// `shown` are the photos on screen, as they are there: they keep their position, or having none, so nothing jumps.
    func timelineAssets(for personId: String, keeping shown: [PersonAsset] = []) async throws -> TimelineAssets {
        let entries = try await loadAssets(for: personId).entries
        await faces.load(personId)
        return await Self.merge(faces.known(for: personId), into: entries, keeping: shown)
    }

    /// Goes up as answers arrive. A page compares it with the count it was built from.
    func faceCount(for personId: String) -> Int { faces.known(for: personId).count }

    /// Asks where this person's face is in these photos, in their order. Cancel it when they are no longer near the screen.
    func lookUpFaces(of personId: String, in photos: [String]) async {
        let checked = assetCache[personId]?.checkedFaceIDs ?? []
        await faces.lookUp(checked.isEmpty ? photos : photos.filter { !checked.contains($0) }, of: personId)
    }

    @concurrent nonisolated static func merge(
        _ answers: [String: FacePositions.Answer], into entries: [PersonAsset], keeping shown: [PersonAsset]
    ) async -> TimelineAssets {
        var entries = entries
        var withheld = false
        let kept = Dictionary(shown.map { ($0.id, $0.faceBox) }, uniquingKeysWith: { first, _ in first })
        for index in entries.indices {
            let id = entries[index].id
            let newest = entries[index].faceBox ?? answers[id]?.box
            if let box = kept[id] {
                entries[index].faceBox = box
                if box != newest { withheld = true }
            } else {
                entries[index].faceBox = newest
            }
        }
        return TimelineAssets(entries: entries, faceCount: answers.count, withheld: withheld)
    }

    private func canReadFaces() async -> Bool {
        if facesGranted { return true }
        guard let permission = KeyPermission.all.first(where: { $0.id == "face.read" }) else { return false }
        facesGranted = await client.status(of: permission) == .granted
        return facesGranted
    }

    /// The faces of these people in one photo. Asks the server at most once per photo and keeps the answer.
    /// Empty when nothing is known, also when the server takes too long.
    func faceBoxes(in photo: String, for people: [String]) async -> [CGRect] {
        guard !people.isEmpty else { return [] }
        let file = dir.appending(path: "photo-faces.json")
        if photoFaces == nil {
            photoFaces =
                (try? Data(contentsOf: file))
                .flatMap { try? JSONDecoder().decode([String: [String: CGRect]].self, from: $0) } ?? [:]
        }
        if let hit = photoFaces?[photo] { return people.compactMap { hit[$0] } }
        // A list that is already in memory may have the boxes. Reading a saved one for a single photo costs more than asking.
        let listed = people.compactMap { id in
            faces.known(for: id)[photo]?.box ?? assetCache[id]?.entries.first { $0.id == photo }?.faceBox
        }
        if listed.count == people.count { return listed }
        guard await canReadFaces() else { return listed }
        let client = client
        let answer = await withTaskGroup(of: [FaceDTO]?.self) { group in
            group.addTask { try? await client.faces(assetId: photo) }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let answer else { return listed }
        var boxes: [String: CGRect] = [:]
        for (id, faces) in Dictionary(grouping: answer.filter { $0.person != nil }, by: { $0.person!.id }) {
            boxes[id] = PersonAsset.largestFaceBox(in: faces)
        }
        // A day has about 12 photos, so this covers months.
        if let count = photoFaces?.count, count >= 2_000 { photoFaces = [:] }
        photoFaces?[photo] = boxes
        if let data = try? JSONEncoder().encode(photoFaces) { try? data.write(to: file, options: .atomic) }
        return people.compactMap { boxes[$0] }
    }

    /// Daydream can rule out a pick from a saved timeline without starting a search.
    func savedTimeline(for personId: String, maxAge: TimeInterval) async -> [PersonAsset]? {
        var saved = assetCache[personId]
        if saved == nil { saved = await readAssets(for: personId) }
        guard let hit = saved,
            Date().timeIntervalSince(hit.date) < maxAge
        else { return nil }
        return hit.entries
    }

    /// A person's saved list. Callers that arrive while it is read share the read.
    private func readAssets(for personId: String) async -> CachedAssets? {
        if let reading = reading[personId] { return await reading.value }
        let task = Task { [files] in
            let saved = await files.read(CachedAssets.self, from: Self.assetFile(for: personId))
            return saved?.format == CachedAssets.version ? saved : nil
        }
        reading[personId] = task
        defer { reading[personId] = nil }
        return await task.value
    }

    private func loadAssets(for personId: String, maxAge: TimeInterval = 3600) async throws -> CachedAssets {
        if let hit = assetCache[personId] { return hit }
        if let t = inflight[personId] { return try await t.value }
        let stale = await readAssets(for: personId)
        // Another caller may have been quicker while this one read.
        if let hit = assetCache[personId] { return hit }
        if let stale {
            let age = Date().timeIntervalSince(stale.date)
            if age < 3600 { assetCache[personId] = stale }
            // An older list goes only to the caller that asked for it. Others still get a fresh one.
            if age < maxAge { return stale }
        }
        if let t = inflight[personId] { return try await t.value }
        let task = Task {
            let cached = try await Self.fetchAssets(for: personId, client: client, stale: stale)
            assetCache[personId] = cached
            files.write(cached, to: Self.assetFile(for: personId))
            return cached
        }
        inflight[personId] = task
        defer { inflight[personId] = nil }
        return try await task.value
    }

    /// Off the main thread from the first page to the last photo: a list can have 50,000 of them.
    @concurrent nonisolated private static func fetchAssets(
        for personId: String, client: ImmichClient, stale: CachedAssets?
    ) async throws -> CachedAssets {
        var filter = SearchFilterDTO()
        filter.personIds = .init(any: [personId])
        let dtos = try await client.metadataSearchAll(filter: filter, limit: .max, withPeople: true)
        var entries = dtos.map { PersonAsset(dto: $0, personID: personId) }
        // Face boxes rarely change: keep the ones looked up before, so a refresh doesn't repeat every /faces call.
        var checked = Set<String>()
        if let stale {
            let oldBoxes = Dictionary(stale.entries.map { ($0.id, $0.faceBox) }, uniquingKeysWith: { a, _ in a })
            for i in entries.indices where entries[i].faceBox == nil && stale.checkedFaceIDs.contains(entries[i].id) {
                entries[i].faceBox = oldBoxes[entries[i].id] ?? nil
                checked.insert(entries[i].id)
            }
        }
        return CachedAssets(format: CachedAssets.version, date: Date(), entries: entries, checkedFaceIDs: checked)
    }

    private static func assetFile(for personId: String) -> String { "assets-\(personId).json" }

    /// Every list so far is on disk.
    func finishSaving() async { await files.finish() }

    private nonisolated struct CachedAssets: Codable, Sendable {
        static let version = 2
        let format: Int
        let date: Date
        var entries: [PersonAsset]
        var checkedFaceIDs: Set<String> = []
    }

    func cachedAssets(for personId: String) -> [Asset]? { assetCache[personId]?.entries.map(\.asset) }

    /// What the Home card shows of each person.
    private(set) var portraits: [String: (day: Int, photo: PersonAsset)] = [:]

    struct LastSeen: Equatable {
        let personID: String
        let visit: Int
    }
    /// The person the People page was left on. The Home card has them in the spotlight, and in its row if they weren't.
    private(set) var lastSeen: LastSeen?

    /// The Home card goes on showing the photo the People page was left on, until tomorrow.
    func keepPortrait(_ photo: PersonAsset, for personId: String) {
        lastSeen = LastSeen(personID: personId, visit: (lastSeen?.visit ?? 0) + 1)
        guard photo.asset.isImage, !photo.asset.isTrashed else { return }
        portraits[personId] = (LocalClock.dayKey(Date()), photo)
    }

    /// A good recent photo of this person for the Home card's portrait strip, with their face box when it can be
    /// looked up (one `/faces` call). Picked once a day.
    func portrait(for personId: String) async -> PersonAsset? {
        let today = LocalClock.dayKey(Date())
        if let hit = portraits[personId], hit.day == today { return hit.photo }
        let recent: [PersonAsset]
        if let cached = assetCache[personId] {
            recent = Array(cached.entries.suffix(40))
        } else {
            var filter = SearchFilterDTO()
            filter.personIds = .init(any: [personId])
            var newest = SearchOrderDTO()
            newest.direction = "desc"
            guard
                let dtos = try? await client.metadataSearchAll(
                    filter: filter, order: newest, limit: 40,
                    withPeople: true, pageSize: 40)
            else { return nil }
            recent = dtos.map { PersonAsset(dto: $0, personID: personId) }
        }
        guard var best = Self.portraitPick(recent) else { return nil }
        if best.faceBox == nil {
            await lookUpFaces(of: personId, in: [best.id])
            best.faceBox = faces.known(for: personId)[best.id]?.box
        }
        portraits[personId] = (today, best)
        return best
    }

    /// Of recent photos: favorites first, then the fewest other named people (so the face is theirs), then newest.
    nonisolated static func portraitPick(_ entries: [PersonAsset]) -> PersonAsset? {
        entries.filter { $0.asset.isImage && !$0.asset.isTrashed }.min { a, b in
            if a.asset.isFavorite != b.asset.isFavorite { return a.asset.isFavorite }
            if a.otherNamedPersonIDs.count != b.otherNamedPersonIDs.count {
                return a.otherNamedPersonIDs.count < b.otherNamedPersonIDs.count
            }
            return a.asset.localDate > b.asset.localDate
        }
    }
}

extension PersonAsset {
    nonisolated init(dto: AssetDTO, personID: String) {
        let people = dto.people ?? []
        let partners = people.filter { $0.id != personID && !$0.name.isEmpty && $0.isHidden != true }
        let faces = people.filter { $0.id == personID }.flatMap { $0.faces ?? [] }
        self.init(
            asset: Asset(dto: dto), otherNamedPersonIDs: Set(partners.map(\.id)),
            faceBox: Self.largestFaceBox(in: faces))
    }

    nonisolated static func largestFaceBox(in faces: [FaceDTO]) -> CGRect? {
        let unitImage = CGRect(x: 0, y: 0, width: 1, height: 1)
        return faces.compactMap { face -> CGRect? in
            guard face.imageWidth > 0, face.imageHeight > 0,
                face.boundingBoxX1 < face.boundingBoxX2, face.boundingBoxY1 < face.boundingBoxY2
            else { return nil }
            let box = face.unitRect.intersection(unitImage)
            return box.isEmpty ? nil : box
        }.max { $0.width * $0.height < $1.width * $1.height }
    }
}

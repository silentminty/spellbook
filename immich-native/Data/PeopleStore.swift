import SwiftUI
import CryptoKit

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

    private let client: ImmichClient
    private let dir: URL
    private var lastRefresh: Date?
    private var assetCache: [String: [Asset]] = [:]
    private var inflight: [String: Task<[Asset], Error>] = [:]

    init(client: ImmichClient) {
        self.client = client
        let digest = SHA256.hash(data: Data(client.server.absoluteString.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "people/\(digest)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: dir.appending(path: "people.json")),
           let cached = try? JSONDecoder().decode(CachedPeople.self, from: data) {
            people = cached.people
            lastRefresh = cached.date
            loaded = true
        }
    }

    private struct CachedPeople: Codable { let date: Date; let people: [PersonInfo] }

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
            // Statistics for the first ~80 (server order already favours named/frequent).
            let head = Array(all.prefix(80))
            let client = self.client
            var counts: [String: Int] = [:]
            await withTaskGroup(of: (String, Int)?.self) { g in
                var it = head.makeIterator()
                for _ in 0..<6 { if let p = it.next() { g.addTask { await Self.count(p.id, client) } } }
                for await r in g {
                    if let r { counts[r.0] = r.1 }
                    if let p = it.next() { g.addTask { await Self.count(p.id, client) } }
                }
            }
            let infos = all.map { PersonInfo(id: $0.id, name: $0.name, birthDate: $0.birthDate, assetCount: counts[$0.id] ?? 0) }
            people = infos.sorted {
                if $0.assetCount != $1.assetCount { return $0.assetCount > $1.assetCount }
                return !$0.name.isEmpty && $1.name.isEmpty
            }
            lastRefresh = Date()
            loaded = true
            error = nil
            if let data = try? JSONEncoder().encode(CachedPeople(date: Date(), people: people)) {
                try? data.write(to: dir.appending(path: "people.json"), options: .atomic)
            }
        } catch {
            self.error = AssetActions.describe(error)
        }
    }

    nonisolated private static func count(_ id: String, _ client: ImmichClient) async -> (String, Int)? {
        guard let n = try? await client.personStatistics(id) else { return nil }
        return (id, n)
    }

    /// Every asset with this person, oldest first (local time). Cached in memory and on disk.
    func assets(for personId: String) async throws -> [Asset] {
        if let hit = assetCache[personId] { return hit }
        if let t = inflight[personId] { return try await t.value }
        let file = dir.appending(path: "assets-\(personId).json")
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode(CachedAssets.self, from: data),
           Date().timeIntervalSince(cached.date) < 3600 {
            assetCache[personId] = cached.assets
            return cached.assets
        }
        let client = self.client
        let task = Task<[Asset], Error> {
            var filter = SearchFilterDTO()
            filter.personIds = .init(any: [personId])
            let dtos = try await client.metadataSearchAll(filter: filter, order: SearchOrderDTO(field: "localDateTime", direction: "asc"))
            return dtos.map(Asset.init(dto:))
        }
        inflight[personId] = task
        defer { inflight[personId] = nil }
        let assets = try await task.value
        assetCache[personId] = assets
        if let data = try? JSONEncoder().encode(CachedAssets(date: Date(), assets: assets)) {
            try? data.write(to: file, options: .atomic)
        }
        return assets
    }

    private struct CachedAssets: Codable { let date: Date; let assets: [Asset] }

    func cachedAssets(for personId: String) -> [Asset]? { assetCache[personId] }
}

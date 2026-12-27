import CryptoKit
import Foundation

/// People on the anniversary days currently on screen, cached for the current wall-clock day.
actor YearsAgoTodayPeopleStore {
    typealias PeopleByAssetID = [String: [PersonDTO]]

    nonisolated struct Query: Hashable, Sendable {
        let day: Spells.YearsAgoTodayDay
        let year: Int
        let firstDate: Date

        init?(day: Spells.YearsAgoTodayDay, year: Int) {
            let key = year * 10_000 + day.key % 10_000
            let date = LocalClock.dateFromDayKey(key)
            guard day.matches(key), LocalClock.dayKey(date) == key else { return nil }
            self.day = day
            self.year = year
            firstDate = date
        }

        var filter: SearchFilterDTO {
            let calendar = LocalClock.calendar
            let nextDate = calendar.date(byAdding: .day, value: 1, to: firstDate)!
            let lastDate = day.matches(LocalClock.dayKey(nextDate)) ? nextDate : firstDate
            // Include the full neighboring UTC days to cover either direction of the local offset.
            let start = calendar.date(byAdding: .day, value: -1, to: firstDate)
            let end = calendar.date(byAdding: .day, value: 2, to: lastDate)
            return SearchFilterDTO(takenAt: .init(gte: start, lt: end))
        }

        func people(in assets: [AssetDTO]) -> PeopleByAssetID {
            var result: PeopleByAssetID = [:]
            for asset in assets where !asset.isTrashed {
                let key = LocalClock.dayKey(asset.localDateTime)
                if key / 10_000 == year, day.matches(key), let people = asset.people, !people.isEmpty {
                    result[asset.id] = people
                }
            }
            return result
        }
    }

    nonisolated struct DailyCache: Codable, Sendable {
        let dayKey: Int
        var byYear: [Int: PeopleByAssetID] = [:]

        func people(for query: Query) -> PeopleByAssetID? {
            guard dayKey == query.day.key else { return nil }
            return byYear[query.year]
        }
    }

    private let client: ImmichClient
    private let file: URL
    private var cache: DailyCache?
    private var inFlight: [Query: Task<PeopleByAssetID, Error>] = [:]

    init(client: ImmichClient) {
        self.client = client
        // Keep face data from different accounts on the same server in separate caches.
        let scope = Data("\(client.server.absoluteString)\n\(client.apiKey)".utf8)
        let digest = SHA256.hash(data: scope).map { String(format: "%02x", $0) }.joined()
        file = URL.cachesDirectory.appending(path: "years-ago-today/\(digest).json")
    }

    func people(today: Date, years: [Int]) async -> PeopleByAssetID {
        let day = Spells.YearsAgoTodayDay(today: today)
        let queries = Set(years).compactMap { Query(day: day, year: $0) }
        guard !queries.isEmpty, !Task.isCancelled else { return [:] }
        if cache?.dayKey != day.key {
            let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(DailyCache.self, from: $0) }
            cache = saved?.dayKey == day.key ? saved : DailyCache(dayKey: day.key)
        }

        do {
            return try await withThrowingTaskGroup(of: PeopleByAssetID.self) { group in
                for query in queries {
                    group.addTask { try await self.load(query) }
                }
                var result: PeopleByAssetID = [:]
                for try await people in group {
                    result.merge(people, uniquingKeysWith: { _, new in new })
                }
                return result
            }
        } catch {
            return [:]
        }
    }

    private func load(_ query: Query) async throws -> PeopleByAssetID {
        if let hit = cache?.people(for: query) { return hit }
        if let task = inFlight[query] { return try await task.value }
        try Task.checkCancellation()

        let task = Task {
            let assets = try await client.metadataSearchAll(filter: query.filter, limit: .max, withPeople: true)
            let result = query.people(in: assets)
            if cache?.dayKey == query.day.key {
                cache?.byYear[query.year] = result
                saveCache()
            }
            return result
        }
        inFlight[query] = task
        defer { inFlight[query] = nil }
        return try await task.value
    }

    private func saveCache() {
        guard let cache, let data = try? JSONEncoder().encode(cache) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

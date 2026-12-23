import Foundation

nonisolated enum SpinRules {
    static let historyLimit = 30
    static let dayCheckLimit = 6
    private static let photoCheckLimit = 8
    private static let recentDayCount = 21

    struct Day: Sendable {
        let dayKey: Int
        /// Newest wall-clock capture first.
        let assets: [Asset]
        let photoCount: Int
        let city: String?
        let thumbhash: String?
        let candidates: [Asset]
        let isWorthLandingOn: Bool

        var date: Date { LocalClock.dateFromDayKey(dayKey) }
        var uncheckedPhoto: Asset { candidates[0] }

        fileprivate init(dayKey: Int, orderedAssets: [Asset]) {
            self.dayKey = dayKey
            assets = orderedAssets
            let photos = orderedAssets.filter(\.isImage)
            photoCount = photos.count
            let cities = orderedAssets.compactMap { asset -> String? in
                guard let city = asset.city?.trimmingCharacters(in: .whitespacesAndNewlines), !city.isEmpty else { return nil }
                return city
            }
            let counts = cities.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            // In a tie, use the city that appears most recently that day.
            let mostVisits = counts.values.max()
            city = cities.first { counts[$0] == mostVisits }
            thumbhash = photos.lazy.compactMap(\.thumbhash).first ?? orderedAssets.lazy.compactMap(\.thumbhash).first
            isWorthLandingOn = photos.count >= 4 || orderedAssets.contains(where: \.isFavorite)
            if photos.isEmpty {
                candidates = [orderedAssets.first(where: \.isFavorite) ?? orderedAssets[0]]
            } else {
                let favorites = Spells.thinned(photos.filter(\.isFavorite), max: photoCheckLimit)
                candidates = favorites + Spells.thinned(photos.filter { !$0.isFavorite }, max: photoCheckLimit - favorites.count)
            }
        }

        /// Used while a new library snapshot is being built after an optimistic removal.
        func excluding(_ removed: Set<String>) -> Day? {
            guard !removed.isEmpty else { return self }
            let remaining = assets.filter { !removed.contains($0.id) }
            guard !remaining.isEmpty else { return nil }
            return remaining.count == assets.count ? self : Day(dayKey: dayKey, orderedAssets: remaining)
        }
    }

    struct Library: Sendable {
        /// Oldest day first, including days that only qualify when the rules relax.
        let days: [Day]
        let assetCount: Int
        private let worthyDays: [Day]

        init(assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) {
            var grouped: [Int: [Asset]] = [:]
            var count = 0
            for var asset in assets where !asset.isTrashed && !removed.contains(asset.id) {
                if let favorite = favorites[asset.id] { asset.isFavorite = favorite }
                grouped[LocalClock.dayKey(asset.localDate), default: []].append(asset)
                count += 1
            }
            days = grouped.sorted { $0.key < $1.key }.map { key, assets in
                Day(dayKey: key, orderedAssets: assets.sorted {
                    $0.localDate != $1.localDate ? $0.localDate > $1.localDate : $0.id < $1.id
                })
            }
            assetCount = count
            worthyDays = days.filter(\.isWorthLandingOn)
        }

        var isAvailable: Bool { assetCount >= Spells.spinMinimumAssets }

        func day(_ key: Int) -> Day? {
            let index = Self.firstIndex(onOrAfter: key, in: days)
            guard index < days.count, days[index].dayKey == key else { return nil }
            return days[index]
        }

        func pick<G: RandomNumberGenerator>(
            today: Date, history: [Int], excluding tried: Set<Int> = [], using rng: inout G
        ) -> Day? {
            // Today is the first of the 21 excluded calendar days.
            let cutoff = LocalClock.calendar.date(byAdding: .day, value: 1 - recentDayCount, to: today) ?? today
            let key = LocalClock.dayKey(cutoff)
            let olderWorthy = Self.firstIndex(onOrAfter: key, in: worthyDays)
            let olderDays = Self.firstIndex(onOrAfter: key, in: days)
            let recent = Set(history.prefix(SpinRules.historyLimit).filter {
                $0 < key && day($0)?.isWorthLandingOn == true
            }.prefix(olderWorthy / 2))

            return Self.pick(worthyDays, count: olderWorthy, excluding: tried.union(recent), using: &rng)
                ?? Self.pick(worthyDays, count: olderWorthy, excluding: tried, using: &rng)
                ?? Self.pick(days, count: olderDays, excluding: tried, using: &rng)
                ?? Self.pick(days, count: days.count, excluding: tried, using: &rng)
        }

        private static func firstIndex(onOrAfter key: Int, in days: [Day]) -> Int {
            var low = 0
            var high = days.count
            while low < high {
                let middle = low + (high - low) / 2
                if days[middle].dayKey < key { low = middle + 1 } else { high = middle }
            }
            return low
        }

        /// Draw uniformly from the remaining indices without copying or scanning a library-sized pool.
        private static func pick<G: RandomNumberGenerator>(
            _ days: [Day], count: Int, excluding: Set<Int>, using rng: inout G
        ) -> Day? {
            let blocked = excluding.compactMap { key -> Int? in
                let index = firstIndex(onOrAfter: key, in: days)
                return index < count && days[index].dayKey == key ? index : nil
            }.sorted()
            let remaining = count - blocked.count
            guard remaining > 0 else { return nil }
            var index = Int.random(in: 0..<remaining, using: &rng)
            for blockedIndex in blocked {
                if blockedIndex > index { break }
                index += 1
            }
            return days[index]
        }
    }

    struct Classification: Equatable, Sendable {
        let isPaper: Bool
        let isPreferred: Bool

        static let unknown = Self(isPaper: false, isPreferred: false)
    }

    /// A nil index means every candidate was paper. Within a priority, keep candidate order.
    static func preferredIndex(in checked: [(asset: Asset, classification: Classification)]) -> Int? {
        checked.indices.lazy.filter { !checked[$0].classification.isPaper }.max {
            priority(checked[$0]) < priority(checked[$1])
        }
    }

    private static func priority(_ checked: (asset: Asset, classification: Classification)) -> Int {
        if checked.asset.isFavorite { return 2 }
        return checked.classification.isPreferred ? 1 : 0
    }

    /// Recent distinct landings, newest first. Keep the full history for when the library grows.
    static func recording(_ dayKey: Int, in history: [Int]) -> [Int] {
        [dayKey] + history.filter { $0 != dayKey }.prefix(historyLimit - 1)
    }
}

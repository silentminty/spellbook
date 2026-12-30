import Foundation

/// Rules for the By heart spell: the favorites of a library, which one comes next, and the years they fall in.
/// Everything here is pure; the random generator is passed in so tests can repeat a draw. Dates are wall-clock
/// dates (see `LocalClock`).
nonisolated enum ByHeart {
    /// The spell shows once the library has this many favorites.
    static let minimumFavorites = 5

    static func availability(count: Int) -> SpellAvailability {
        count >= minimumFavorites ? .available : .unavailable("Needs \(minimumFavorites) favorites")
    }

    /// Every favorite that isn't trashed or removed, photos and videos, newest first.
    struct Library: Sendable {
        let favorites: [Asset]
        /// Where each favorite sits in `favorites`.
        private let positions: [String: Int]

        init(assets: [Asset], removed: Set<String> = [], favorites overrides: [String: Bool] = [:]) {
            var found: [Asset] = []
            for asset in assets where !asset.isTrashed && !removed.contains(asset.id) {
                guard overrides[asset.id] ?? asset.isFavorite else { continue }
                found.append(asset)
            }
            found.sort(by: ByHeart.newestFirst)
            favorites = found
            positions = Dictionary(found.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        var count: Int { favorites.count }
        var isAvailable: Bool { count >= ByHeart.minimumFavorites }
        func contains(_ id: String) -> Bool { positions[id] != nil }
        func asset(_ id: String) -> Asset? { positions[id].map { favorites[$0] } }
    }

    /// Wall-clock capture, newest first; ties are broken by id so the order is stable.
    static func newestFirst(_ lhs: Asset, _ rhs: Asset) -> Bool {
        let (l, r) = (lhs.localDate, rhs.localDate)
        return l != r ? l > r : lhs.id < rhs.id
    }

    // MARK: Which favorite comes next

    /// The favorite to bring next, never `current`. Favorites that were never shown come first, drawn at random;
    /// after that, the one shown longest ago. `shown` lists ids from the longest ago to the latest; ids that aren't
    /// favorites any more are ignored. Nil when there is no favorite besides `current`.
    static func next(
        in library: Library, shown: [String], excluding current: String?, using rng: inout some RandomNumberGenerator
    ) -> Asset? {
        let favorites = library.favorites
        let seen = Set(shown)
        // Usually a few random tries find one that was never shown, without going through a large library.
        for _ in 0..<16 {
            guard let asset = favorites.randomElement(using: &rng) else { return nil }
            if asset.id != current && !seen.contains(asset.id) { return asset }
        }
        var unseen = 0
        for asset in favorites where asset.id != current && !seen.contains(asset.id) { unseen += 1 }
        if unseen > 0 {
            var skip = Int.random(in: 0..<unseen, using: &rng)
            for asset in favorites where asset.id != current && !seen.contains(asset.id) {
                if skip == 0 { return asset }
                skip -= 1
            }
        }
        for id in shown where id != current {
            if let asset = library.asset(id) { return asset }
        }
        return nil
    }

    /// `history` with `id` as the latest shown. Each id appears once.
    static func recording(_ id: String, in history: [String]) -> [String] {
        var result = history.filter { $0 != id }
        result.append(id)
        return result
    }

    /// `history` without favorites that are gone, and without repeats (the first mention is dropped).
    static func forgetting(_ history: [String], keeping library: Library) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for id in history.reversed() where library.contains(id) && seen.insert(id).inserted { result.append(id) }
        return result.reversed()
    }

    // MARK: The wall

    /// The small favorites that hang around a large one. `id` tells walls apart; it stays when two photos trade places.
    struct Wall: Sendable, Equatable {
        let id: Int
        var others: [Asset]
    }

    /// Up to `count` favorites to hang around another one, drawn at random: none of `excluded`, and those in `avoided`
    /// (on the wall before) only when there aren't enough others. Upright and wide photos take turns while both last.
    static func others(
        in library: Library, count: Int, excluding excluded: Set<String>, avoiding avoided: Set<String> = [],
        using rng: inout some RandomNumberGenerator
    ) -> [Asset] {
        let favorites = library.favorites
        guard count > 0, !favorites.isEmpty else { return [] }
        // A large library is sampled, never shuffled whole.
        let pool: [Asset]
        if favorites.count <= 300 {
            pool = favorites.shuffled(using: &rng)
        } else {
            var taken: Set<Int> = []
            while taken.count < 120 { taken.insert(Int.random(in: 0..<favorites.count, using: &rng)) }
            pool = taken.sorted().map { favorites[$0] }.shuffled(using: &rng)
        }
        let allowed = pool.filter { !excluded.contains($0.id) }
        let fresh = allowed.filter { !avoided.contains($0.id) }
        var chosen = Array(fresh.prefix(count * 2))
        if chosen.count < count {
            chosen += allowed.filter { avoided.contains($0.id) }.prefix(count - chosen.count)
        }
        var upright = chosen.filter { $0.ratio < 1 }[...], wide = chosen.filter { $0.ratio >= 1 }[...]
        var result: [Asset] = []
        while result.count < count {
            let first = result.count.isMultiple(of: 2) ? upright.popFirst() : wide.popFirst()
            guard let asset = first ?? upright.popFirst() ?? wide.popFirst() else { break }
            result.append(asset)
        }
        return result
    }

    // MARK: Going back and forward

    /// The favorites shown since the page opened, in order, and where the page stands among them.
    struct Trail: Equatable, Sendable {
        private(set) var ids: [String] = []
        private(set) var position = -1

        var canGoBack: Bool { position > 0 }
        var canGoForward: Bool { position < ids.count - 1 }
        var current: String? { ids.indices.contains(position) ? ids[position] : nil }
        /// The favorite `back()` would move to, without moving.
        var peekBack: String? { canGoBack ? ids[position - 1] : nil }
        /// The favorite `forward()` would move to, without moving.
        var peekForward: String? { canGoForward ? ids[position + 1] : nil }

        init(startingAt id: String? = nil) {
            if let id {
                ids = [id]
                position = 0
            }
        }

        /// Moves to the favorite before; nil at the first one.
        mutating func back() -> String? {
            guard canGoBack else { return nil }
            position -= 1
            return ids[position]
        }

        /// Moves to the favorite after, when the page has already been there; nil at the end.
        mutating func forward() -> String? {
            guard canGoForward else { return nil }
            position += 1
            return ids[position]
        }

        /// A new favorite arrives after the current one, and whatever lay ahead of it is forgotten. The current one can
        /// be asked for again; it stays where it is.
        mutating func arrive(_ id: String) {
            guard id != current else { return }
            ids = Array(ids.prefix(position + 1)) + [id]
            position = ids.count - 1
        }

        /// `id` takes the place of the current one: they traded places on the same wall. An earlier or later visit to it
        /// is forgotten, so no wall is on the way twice.
        mutating func replaceCurrent(with id: String) {
            guard ids.indices.contains(position), id != current else { return }
            ids[position] = id
            let before = ids[..<position].filter { $0 != id }
            ids = before + [id] + ids[(position + 1)...].filter { $0 != id }
            position = before.count
        }

        /// Drops favorites that are gone. The page stays on the nearest one before its place, or before the first
        /// one when there is none, so going forward continues along what is left.
        mutating func forget(keeping library: Library) {
            var kept: [String] = []
            var newPosition = -1
            for (index, id) in ids.enumerated() where library.contains(id) {
                // Two visits to one favorite can end up side by side; they count as one.
                if kept.last != id { kept.append(id) }
                if index <= position { newPosition = kept.count - 1 }
            }
            ids = kept
            position = newPosition
        }
    }

    // MARK: By year

    struct YearSection: Hashable, Sendable {
        let year: Int
        /// Newest first.
        let assets: [Asset]
        /// The year's newest favorite.
        var cover: Asset? { assets.first }
        var subtitle: String { ByHeart.countLine(assets.count) }
    }

    /// `favorites` (newest first) split by wall-clock year, newest year first.
    static func sections(_ favorites: [Asset]) -> [YearSection] {
        var years: [Int] = []
        var grouped: [Int: [Asset]] = [:]
        for asset in favorites {
            let year = LocalClock.year(asset.localDate)
            if grouped[year] == nil { years.append(year) }
            grouped[year, default: []].append(asset)
        }
        return years.sorted(by: >).map { YearSection(year: $0, assets: grouped[$0] ?? []) }
    }

    /// "312 favorites", "1 favorite".
    static func countLine(_ count: Int) -> String { "\(count) \(count == 1 ? "favorite" : "favorites")" }

    /// The day All photos opens on from the year in view: the day of that year's newest favorite.
    static func timelineDay(year: Int, in sections: [YearSection]) -> Date? {
        sections.first { $0.year == year }?.cover.map { LocalClock.startOfDay($0.localDate) }
    }

    /// The label on the By heart page's middle button.
    static func allFavoritesLabel(_ count: Int) -> String { "All \(countLine(count))" }
}

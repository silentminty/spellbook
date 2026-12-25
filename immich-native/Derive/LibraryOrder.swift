import Foundation

/// The one order the library is sorted in, and what follows from it. `LibraryIndex` sorts once for everyone: a rule that
/// needs this order only has to sort when it gets other photos.
nonisolated enum LibraryOrder {
    /// The timeline's months (newest first) as one list, in the order of `ByHeart.newestFirst`.
    static func newestFirst(_ months: [[Asset]]) -> [Asset] {
        var all: [Asset] = []
        all.reserveCapacity(months.reduce(0) { $0 + $1.count })
        for month in months { all += sorted(month) }
        // The server decides which month a photo is in. One close to midnight may belong in the month next to it.
        return sorted(all)
    }

    /// Sorts only what isn't sorted yet.
    static func sorted(_ assets: [Asset]) -> [Asset] {
        isNewestFirst(assets) ? assets : assets.sorted(by: ByHeart.newestFirst)
    }

    static func isNewestFirst(_ assets: [Asset]) -> Bool {
        assets.indices.dropFirst().allSatisfy { !ByHeart.newestFirst(assets[$0], assets[$0 - 1]) }
    }

    /// Photos split where the wall-clock day changes, so the calendar is asked once per day and not once per photo.
    /// In sorted photos each day comes once. In others a day can come more often.
    static func days(_ assets: [Asset]) -> [(key: Int, assets: ArraySlice<Asset>)] {
        var days: [(key: Int, assets: ArraySlice<Asset>)] = []
        var start = 0
        while start < assets.count {
            let day = dayNumber(assets[start])
            var end = start + 1
            while end < assets.count, dayNumber(assets[end]) == day { end += 1 }
            days.append((LocalClock.dayKey(assets[start].localDate), assets[start..<end]))
            start = end
        }
        return days
    }

    /// `LocalClock` counts in GMT, where each day has 86,400 seconds.
    private static func dayNumber(_ asset: Asset) -> Double {
        (asset.localDate.timeIntervalSinceReferenceDate / 86_400).rounded(.down)
    }

    /// The photos that aren't in the trash, in the same order.
    static func outsideTrash(_ assets: [Asset]) -> [Asset] {
        assets.contains(where: \.isTrashed) ? assets.filter { !$0.isTrashed } : assets
    }

    /// The photos with the removals and hearts made in the app laid over them, in the same order.
    static func applying(removed: Set<String>, favorites: [String: Bool], to assets: [Asset]) -> [Asset] {
        guard !removed.isEmpty || !favorites.isEmpty else { return assets }
        return assets.compactMap { asset in
            guard !removed.contains(asset.id) else { return nil }
            guard let favorite = favorites[asset.id], favorite != asset.isFavorite else { return asset }
            var asset = asset
            asset.isFavorite = favorite
            return asset
        }
    }
}

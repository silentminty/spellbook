import Foundation

/// The "living" tile of a month in the All photos mosaic: a 2×2 tile that crossfades through a few of the month's photos.
nonisolated enum MosaicHero {
    static let maxPicks = 3

    /// Up to three photos for one month: favorites first, then images spread evenly across the month.
    /// Videos and trashed photos are never picked. The same input always gives the same output, in the
    /// order they should show (the first pick is the hero's resting photo).
    static func picks(_ assets: [Asset]) -> [Asset] {
        let images = assets.filter { $0.isImage && !$0.isTrashed }
        guard !images.isEmpty else { return [] }
        let favorites = images.filter(\.isFavorite)
        var out = spread(favorites, count: maxPicks)
        if out.count < maxPicks {
            let taken = Set(out.map(\.id))
            out += spread(images.filter { !taken.contains($0.id) }, count: maxPicks - out.count)
        }
        return out
    }

    /// `count` items at the middles of `count` equal slices of `items` (all of them when there are fewer).
    private static func spread(_ items: [Asset], count: Int) -> [Asset] {
        guard !items.isEmpty, count > 0 else { return [] }
        if items.count <= count { return items }
        return (0..<count).map { items[(2 * $0 + 1) * items.count / (2 * count)] }
    }

    /// Which side the hero sits on: leading on even months, trailing on odd ones (`month` is 1...12).
    /// A month too small to fill the tiles beside the hero always leads, so its gap sits at the far edge
    /// instead of in front of the hero.
    static func heroLeading(month: Int, besideFilled: Bool = true) -> Bool { month % 2 == 0 || !besideFilled }
}

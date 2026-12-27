/// Which photos of a person need a face position now. A month's portrait and cover are chosen among all its photos
/// (favorites first, then the largest face), so whole months are asked for: the ones on screen, then their neighbors.
nonisolated enum FaceWindow {
    /// Ids to ask about, the nearest months first, in groups of whole months. The months shown and one on each side
    /// always count. Further months join until the window holds about `limit` photos.
    static func batches(
        _ months: [PersonTimeline.Month], around shown: Set<Int>, limit: Int = 150,
        batch: Int = 40
    ) -> [[String]] {
        guard let first = months.firstIndex(where: { shown.contains($0.id) }),
            let last = months.lastIndex(where: { shown.contains($0.id) })
        else { return [] }
        var order = Array((first...last).reversed())
        var count = order.reduce(0) { $0 + candidates(months[$1]).count }
        var distance = 1
        while distance == 1 || count < limit {
            let next = [last + distance, first - distance].filter(months.indices.contains)
            if next.isEmpty { break }
            for index in next where distance == 1 || count < limit {
                order.append(index)
                count += candidates(months[index]).count
            }
            distance += 1
        }
        var batches: [[String]] = []
        var current: [String] = []
        for index in order {
            current += candidates(months[index]).filter { $0.faceBox == nil }.map(\.id)
            if current.count >= batch {
                batches.append(current)
                current = []
            }
        }
        if !current.isEmpty { batches.append(current) }
        return batches
    }

    /// The photos the newest portrait is chosen from.
    static func opening(_ entries: [PersonAsset]) -> [String] {
        let images = entries.filter { $0.asset.isImage && !$0.asset.isTrashed }
        guard let newest = images.map({ LocalClock.monthKey($0.asset.localDate) }).max() else { return [] }
        return images.filter { $0.faceBox == nil && LocalClock.monthKey($0.asset.localDate) == newest }.map(\.id)
    }

    /// Newest first. Videos aren't picked; a month without photos shows its newest one.
    private static func candidates(_ month: PersonTimeline.Month) -> [PersonAsset] {
        let images = month.assets.filter(\.asset.isImage)
        return images.isEmpty ? month.assets.suffix(1) : images.reversed()
    }
}

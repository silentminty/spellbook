import Foundation

/// Chooses which thumbnails to warm around the rows being scrolled into view.
///
/// The window is small and ordered nearest-first, so a replacement window (after the
/// scroll moves on) can drop whatever has not started yet.
enum PrefetchWindow {
    /// Asset ids to prefetch around `center`, nearest first, without any that `skip` rejects.
    ///
    /// Rows ahead of the scroll direction reach `reach` rows; rows behind reach half as far
    /// (the user is more likely to keep going than to turn around). The row at `center` is
    /// left out: it is already on screen and its tiles load themselves.
    static func ids(
        rowCount: Int, center: Int, reach: Int, limit: Int, forward: Bool,
        assetIDs: (Int) -> [String], skip: (String) -> Bool
    ) -> [String] {
        guard rowCount > 0, reach > 0, limit > 0 else { return [] }
        var out: [String] = []
        var seen = Set<String>()
        func take(_ row: Int) {
            guard row >= 0, row < rowCount else { return }
            for id in assetIDs(row) where out.count < limit && !skip(id) && seen.insert(id).inserted {
                out.append(id)
            }
        }
        let step = forward ? 1 : -1
        for d in 1...reach where out.count < limit {
            take(center + step * d)
            if d % 2 == 0 { take(center - step * (d / 2)) }
        }
        return out
    }

    /// The same for a plain grid, where every row but the last holds `columns` items.
    static func ids(
        itemIDs: [String], columns: Int, center: Int, reach: Int, limit: Int, forward: Bool, skip: (String) -> Bool
    ) -> [String] {
        guard columns > 0 else { return [] }
        return ids(
            rowCount: (itemIDs.count + columns - 1) / columns, center: center, reach: reach, limit: limit,
            forward: forward,
            assetIDs: { Array(itemIDs[$0 * columns..<min(itemIDs.count, ($0 + 1) * columns)]) }, skip: skip)
    }
}

import SwiftUI

/// Month colors for the All photos jump list, published per month (key yyyymm).
///
/// Colors come from the months the timeline has loaded, are computed off the main thread, and are cached
/// on disk (`MonthPaletteCache`) so a later launch shows them before any month loads. Views never wait:
/// a month with no color yet draws a faint neutral.
@Observable final class MonthPaletteStore {
    /// One month to color, with its yyyymm key.
    struct Month: Sendable {
        let key: Int
        let input: MonthPaletteInput
    }

    /// Month key → 0xRRGGBB colors.
    private(set) var colors: [Int: [UInt32]] = [:]

    @ObservationIgnored private let cache: MonthPaletteCache
    @ObservationIgnored private var entries: [String: MonthPaletteCache.Entry] = [:]
    @ObservationIgnored private var diskRead = false
    @ObservationIgnored private var pending: [Month]?
    @ObservationIgnored private var worker: Task<Void, Never>?

    init(cache: MonthPaletteCache) { self.cache = cache }

    /// Recolors from the timeline's months. Always pass every month, loaded or not: months left out of the
    /// input are dropped from the disk cache. Calls made while a run is in flight collapse into one rerun
    /// with the latest input.
    func refresh(_ buckets: [TimelineBucket]) {
        refresh(
            months: buckets.map {
                Month(
                    key: LocalClock.monthKey($0.date),
                    input: MonthPaletteInput(id: $0.id, count: $0.count, assets: $0.assets))
            })
    }

    func refresh(months: [Month]) {
        pending = months
        guard worker == nil else { return }
        worker = Task { await drain() }
    }

    /// Waits for the current run, including a rerun queued behind it.
    func settle() async { await worker?.value }

    private func drain() async {
        if !diskRead {
            entries = await Self.readDisk(cache)
            diskRead = true
        }
        while let months = pending {
            pending = nil
            let result = await Self.compute(months.map(\.input), cached: entries, cache: cache)
            entries = result.entries
            let next = Self.merge(previous: colors, months: months, result: result.colors)
            if next != colors { colors = next }
        }
        worker = nil  // no suspension since the last `pending` check, so no refresh is lost
    }

    /// Colors by month key: this run's colors, else the month's previous color (a month whose count just
    /// changed keeps its old color until its photos load again), and nothing for months no longer present.
    static func merge(previous: [Int: [UInt32]], months: [Month], result: [String: [UInt32]]) -> [Int: [UInt32]] {
        var out: [Int: [UInt32]] = [:]
        for m in months {
            if let c = result[m.input.id] { out[m.key] = c } else if let old = previous[m.key] { out[m.key] = old }
        }
        return out
    }

    @concurrent nonisolated private static func readDisk(_ cache: MonthPaletteCache) async -> [String: MonthPaletteCache
        .Entry]
    {
        cache.read()
    }

    @concurrent nonisolated private static func compute(
        _ inputs: [MonthPaletteInput], cached: [String: MonthPaletteCache.Entry],
        cache: MonthPaletteCache
    ) async -> MonthPaletteCache.Result {
        let result = MonthPaletteCache.resolve(inputs, cached: cached)
        if result.changed { cache.write(result.entries) }
        return result
    }
}

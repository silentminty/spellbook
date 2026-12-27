import Foundation

/// Picks the month All photos should open when asked for one that may have no photos.
nonisolated enum MonthJump {
    /// The key (yyyymm, see `LocalClock.monthKey`) in `available` closest to `target` in calendar months.
    /// A tie goes to the later month. Nil when `available` is empty.
    static func nearest(to target: Int, in available: [Int]) -> Int? {
        func index(_ key: Int) -> Int { key / 100 * 12 + key % 100 - 1 }
        let t = index(target)
        return available.min { a, b in
            let da = abs(index(a) - t), db = abs(index(b) - t)
            return da != db ? da < db : a > b
        }
    }
}

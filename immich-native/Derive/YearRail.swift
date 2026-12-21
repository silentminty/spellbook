import Foundation

/// Model of the left-edge year tabs: one tab per year that has photos, newest first (top to bottom),
/// and the mapping from a finger position along the column to a month.
nonisolated struct YearRail: Equatable, Sendable {
    struct Tab: Equatable, Sendable {
        let year: Int
        let count: Int
    }

    /// A spot on the rail: a year tab and a calendar month inside it (December at the top of a tab, January at the bottom).
    struct Slot: Equatable, Sendable {
        let year: Int
        let month: Int
        var key: Int { year * 100 + month }
    }

    /// Newest year first.
    let tabs: [Tab]
    private let available: [Int]

    /// `counts`: month key (yyyymm) → number of photos.
    init(counts: [Int: Int]) {
        let live = counts.filter { $0.value > 0 }
        available = live.keys.sorted()
        var perYear: [Int: Int] = [:]
        for (k, c) in live { perYear[k / 100, default: 0] += c }
        tabs = perYear.keys.sorted(by: >).map { Tab(year: $0, count: perYear[$0] ?? 0) }
    }

    var isEmpty: Bool { tabs.isEmpty }

    /// The slot at `position` (0 = top of the column ... 1 = bottom). Tabs share the column equally.
    func slot(at position: Double) -> Slot? {
        guard !tabs.isEmpty else { return nil }
        let p = min(1, max(0, position)) * Double(tabs.count)
        let i = min(tabs.count - 1, Int(p))
        let within = min(1, max(0, p - Double(i)))
        return Slot(year: tabs[i].year, month: 12 - min(11, Int(within * 12)))
    }

    /// The month with photos nearest to `slot` (ties go later): where the grid should scroll.
    func bucketKey(for slot: Slot) -> Int? { MonthJump.nearest(to: slot.key, in: available) }

    /// The bucket key at `position`.
    func bucketKey(at position: Double) -> Int? { slot(at: position).flatMap(bucketKey(for:)) }

    /// Where the finger went between two positions, for haptics: a light tick on a new month, a medium one on a new year.
    enum Crossing: Equatable, Sendable { case none, month, year }

    func crossing(from a: Double, to b: Double) -> Crossing {
        guard let s = slot(at: a), let t = slot(at: b) else { return .none }
        if s.year != t.year { return .year }
        return s.month != t.month ? .month : .none
    }

    /// Where a tab starts and ends along the column (0...1), for drawing and hit testing.
    func span(ofYear year: Int) -> ClosedRange<Double>? {
        guard let i = tabs.firstIndex(where: { $0.year == year }) else { return nil }
        let h = 1 / Double(tabs.count)
        return Double(i) * h...Double(i + 1) * h
    }

    /// Column position of the middle of a month's cell, so the current month can be marked.
    func position(ofMonthKey key: Int) -> Double? {
        guard let i = tabs.firstIndex(where: { $0.year == key / 100 }) else { return nil }
        let m = key % 100
        guard (1...12).contains(m) else { return nil }
        return (Double(i) + (Double(12 - m) + 0.5) / 12) / Double(tabs.count)
    }

    /// The month with photos `step` places away from `key` (positive = newer), for VoiceOver; nil past either end.
    func adjacent(to key: Int, by step: Int) -> Int? {
        guard let near = MonthJump.nearest(to: key, in: available), let i = available.firstIndex(of: near) else { return nil }
        let j = i + step
        return available.indices.contains(j) ? available[j] : nil
    }
}

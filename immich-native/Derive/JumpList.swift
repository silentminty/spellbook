import Foundation

/// Model of the All photos jump list: one row per year (newest first), 12 months each.
/// Months are keyed yyyymm (see `LocalClock.monthKey`). Pure; the view adds colors from `MonthColors`.
nonisolated struct JumpList: Equatable, Sendable {
    struct Month: Equatable, Sendable {
        let year: Int
        /// 1...12.
        let month: Int
        let count: Int
        var key: Int { year * 100 + month }
        /// Empty months are faint and can't be tapped.
        var enabled: Bool { count > 0 }
        /// 0...1: this month's count relative to the busiest month (0 when empty).
        let brightness: Double
        /// Opacity to draw an enabled month at: never so dark that it disappears.
        var displayBrightness: Double { enabled ? JumpList.minimumBrightness + (1 - JumpList.minimumBrightness) * brightness : 0 }
    }

    struct Year: Equatable, Sendable {
        let year: Int
        /// Always 12, January first.
        let months: [Month]
        var count: Int { months.reduce(0) { $0 + $1.count } }

        /// The month under a finger at `fraction` (0 at the row's leading edge ... 1 at its trailing edge).
        func month(atFraction fraction: Double) -> Int {
            min(12, max(1, Int(min(1, max(0, fraction)) * 12) + 1))
        }

        /// The month a VoiceOver swipe moves to: the next month with photos in `delta`'s direction
        /// (positive = later), or `month` itself at the ends of the year.
        func step(from month: Int, by delta: Int) -> Int {
            let dir = delta >= 0 ? 1 : -1
            var m = month + dir
            while (1...12).contains(m) {
                if months[m - 1].enabled { return m }
                m += dir
            }
            return month
        }

        /// The month a row starts on for VoiceOver: `preferred` if it has photos, else the latest month that does.
        func startMonth(preferring preferred: Int?) -> Int {
            if let preferred, (1...12).contains(preferred), months[preferred - 1].enabled { return preferred }
            return months.last(where: \.enabled)?.month ?? 12
        }

        /// "March, 120 photos".
        func spoken(month: Int) -> String {
            let c = months[month - 1].count
            return "\(JumpList.monthName(month)), \(c) \(c == 1 ? "photo" : "photos")"
        }
    }

    /// Full month name for `month` 1...12 in the user's language.
    static func monthName(_ month: Int) -> String {
        let names = LocalClock.calendar.monthSymbols
        return names[min(names.count, max(1, month)) - 1]
    }

    /// Faintest an enabled month is drawn.
    static let minimumBrightness = 0.35

    enum Chip: CaseIterable, Sendable {
        case yearAgo, fiveYearsAgo, firstPhoto
        var title: String {
            switch self {
            case .yearAgo: "A year ago"
            case .fiveYearsAgo: "5 years ago"
            case .firstPhoto: "The first photo"
            }
        }
    }

    /// Newest year first, including years in between with no photos.
    let years: [Year]
    /// The largest month count.
    let busiest: Int
    private let enabledKeys: [Int]

    /// `counts`: month key → number of photos.
    init(counts: [Int: Int]) {
        let live = counts.filter { $0.value > 0 }
        enabledKeys = live.keys.sorted()
        busiest = live.values.max() ?? 0
        guard let lo = enabledKeys.first, let hi = enabledKeys.last else { years = []; return }
        let top = Double(max(1, busiest))
        years = stride(from: hi / 100, through: lo / 100, by: -1).map { y in
            Year(year: y, months: (1...12).map { m in
                let c = live[y * 100 + m] ?? 0
                return Month(year: y, month: m, count: c, brightness: Double(c) / top)
            })
        }
    }

    var isEmpty: Bool { years.isEmpty }
    var totalMonths: Int { enabledKeys.count }
    /// "11 YEARS · 132 MONTHS" counts years that have photos.
    var yearsWithPhotos: Int { Set(enabledKeys.map { $0 / 100 }).count }

    func month(key: Int) -> Month? {
        years.first { $0.year == key / 100 }?.months[safe: key % 100 - 1]
    }

    /// The key a tap or scrub should land on: `key` itself when it has photos, else the nearest month that does.
    func landing(for key: Int) -> Int? { MonthJump.nearest(to: key, in: enabledKeys) }

    /// Where a quick chip goes, or nil when its month isn't in the library (the chip is then hidden).
    /// "A year ago" and "5 years ago" are the same month of an earlier year as `today`; the first photo is the oldest month.
    func target(_ chip: Chip, today: Date) -> Int? {
        let now = LocalClock.monthKey(today)
        switch chip {
        case .yearAgo: return enabledKeys.contains(now - 100) ? now - 100 : nil
        case .fiveYearsAgo: return enabledKeys.contains(now - 500) ? now - 500 : nil
        case .firstPhoto: return enabledKeys.first
        }
    }

    /// The chips to show, in order.
    func chips(today: Date) -> [(chip: Chip, key: Int)] {
        Chip.allCases.compactMap { c in target(c, today: today).map { (c, $0) } }
    }
}

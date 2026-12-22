import CoreGraphics
import Foundation

nonisolated enum YearsAgoTodayNavigation {
    enum Step: Int { case older = 1, newer = -1 }

    /// The Home card's fan as a carousel over `years` (newest first), laid out like a timeline: the front year,
    /// the next older year peeking on the left and the next newer year on the right. It stops at both ends.
    struct Fan: Equatable {
        let newer: Int?
        let front: Int?
        let older: Int?
    }

    static func fan(_ years: [Int], front: Int?) -> Fan {
        guard !years.isEmpty else { return Fan(newer: nil, front: nil, older: nil) }
        let index = frontIndex(years, front: front)
        return Fan(newer: index > 0 ? years[index - 1] : nil,
                   front: years[index],
                   older: index + 1 < years.count ? years[index + 1] : nil)
    }

    /// The year one step from the front, or nil at that end (no looping).
    static func nextYear(_ years: [Int], front: Int?, step: Step) -> Int? {
        guard !years.isEmpty else { return nil }
        let index = frontIndex(years, front: front) + step.rawValue
        return years.indices.contains(index) ? years[index] : nil
    }

    /// Back in time is to the left: a finger moving right pulls the older year in from the left, moving left pulls
    /// the newer one in from the right.
    static func swipeStep(_ translation: CGSize) -> Step? {
        guard abs(translation.width) > max(42, abs(translation.height)) else { return nil }
        return translation.width > 0 ? .older : .newer
    }

    /// The newest year is already below the date title at the top of the page.
    static func initialScrollYear(_ years: [Int], requested: Int?) -> Int? {
        guard let requested, years.dropFirst().contains(requested) else { return nil }
        return requested
    }

    static func timelineDate(today: Date, years: [Int], visibleYear: Int?) -> Date? {
        guard let year = years.first(where: { $0 == visibleYear }) ?? years.first else { return nil }
        let key = LocalClock.dayKey(today)
        let month = (key / 100) % 100
        let first = LocalClock.date(year: year, month: month)
        let lastDay = LocalClock.calendar.range(of: .day, in: .month, for: first)?.last ?? 1
        return LocalClock.date(year: year, month: month, day: min(key % 100, lastDay))
    }

    private static func frontIndex(_ years: [Int], front: Int?) -> Int {
        front.flatMap { years.firstIndex(of: $0) } ?? 0
    }
}

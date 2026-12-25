import Foundation

/// The two lines above the Viewer's photo: a small one with weekday, time and place, and the date as the title.
nonisolated struct PhotoHeading: Equatable, Sendable {
    /// "Today", "Yesterday" or "December 19".
    let title: String
    /// "Fri · 18:42 · Vík, Iceland", or "Fri · 2024 · 18:42 · Vík, Iceland" when it isn't this year. The place is last,
    /// so that a long one is what gets cut off.
    let detail: String
    /// The same with only the town, for when the whole place doesn't fit.
    let shortDetail: String

    /// `date` and `now` are wall-clock times at the photo's place (see `LocalClock`).
    init(date: Date, now: Date, place: String?) {
        title =
            switch LocalClock.daysBetween(date, now) {
            case 0: "Today"
            case 1: "Yesterday"
            default: LocalClock.string(date, .dayMonthLong)
            }
        var parts = [LocalClock.string(date, .weekdayShort)]
        if LocalClock.year(date) != LocalClock.year(now) { parts.append(LocalClock.string(date, .year)) }
        parts.append(LocalClock.clock(date))
        func line(_ place: String?) -> String {
            (parts + [place].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · ")
        }
        detail = line(place)
        shortDetail = line(place?.components(separatedBy: ",").first)
    }
}

import Foundation

/// Wall-clock time at capture. Immich's `localDateTime` is the photographer's
/// wall clock expressed as if it were UTC, so every local-time calculation in the
/// app uses a GMT calendar on that value — never the device time zone.
nonisolated enum LocalClock {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        c.locale = Locale.current
        c.firstWeekday = Calendar.current.firstWeekday
        return c
    }()

    static func local(fromUTC utc: Date, offsetHours: Double) -> Date {
        utc.addingTimeInterval(offsetHours * 3600)
    }

    /// yyyymmdd for grouping by local day.
    static func dayKey(_ local: Date) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: local)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    static func daysBetween(_ from: Date, _ to: Date) -> Int {
        LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(from), to: LocalClock.startOfDay(to)).day
            ?? 0
    }

    /// Between two day keys.
    static func daysBetween(_ from: Int, _ to: Int) -> Int {
        daysBetween(dateFromDayKey(from), dateFromDayKey(to))
    }

    /// The day key of today, where the device is.
    static func today() -> Int {
        dayKey(local(fromUTC: Date(), offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600))
    }

    /// "Mon d–d, yyyy · N days"
    static func tripLabel(start: Date, end: Date, days: Int) -> String {
        "\(dayRange(start: start, end: end)) · \(days) day\(days == 1 ? "" : "s")"
    }

    /// "Mon d–d, yyyy", or "Mon d–d" without the year. Dates in different years always show both.
    static func dayRange(start: Date, end: Date, showsYear: Bool = true) -> String {
        let s = calendar.dateComponents([.year, .month, .day], from: start)
        let e = calendar.dateComponents([.year, .month, .day], from: end)
        if s.year != e.year { return "\(string(start, .dayMonthYear)) – \(string(end, .dayMonthYear))" }
        let first = string(start, .dayMonth)
        let range =
            s.month != e.month
            ? "\(first) – \(string(end, .dayMonth))" : s.day == e.day ? first : "\(first)–\(e.day ?? 0)"
        return showsYear ? "\(range), \(s.year ?? 0)" : range
    }

    static func monthKey(_ local: Date) -> Int {
        let c = calendar.dateComponents([.year, .month], from: local)
        return (c.year ?? 0) * 100 + (c.month ?? 0)
    }

    static func year(_ local: Date) -> Int { calendar.component(.year, from: local) }
    static func hour(_ local: Date) -> Int { calendar.component(.hour, from: local) }
    static func minuteOfDay(_ local: Date) -> Int {
        // In GMT each day has 86,400 seconds, so this doesn't need the calendar. Rules ask it for every photo.
        let seconds = local.timeIntervalSinceReferenceDate
        return Int(((seconds - (seconds / 86_400).rounded(.down) * 86_400) / 60).rounded(.down))
    }

    static func startOfDay(_ local: Date) -> Date { calendar.startOfDay(for: local) }
    static func startOfMonth(_ local: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: local)) ?? local
    }
    static func startOfYear(_ local: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year], from: local)) ?? local
    }

    static func date(year: Int, month: Int = 1, day: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    static func dateFromDayKey(_ key: Int) -> Date {
        date(year: key / 10000, month: (key / 100) % 100, day: key % 100)
    }

    // MARK: Formatting (all GMT so local wall-clock values print as captured)

    private static func style(_ base: Date.FormatStyle) -> Date.FormatStyle {
        var s = base
        s.timeZone = TimeZone(secondsFromGMT: 0)!
        return s
    }

    static func string(_ d: Date, _ format: Format) -> String {
        switch format {
        case .time: d.formatted(style(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
        case .hourMinute: d.formatted(style(.dateTime.hour().minute()))
        case .weekdayShort: d.formatted(style(.dateTime.weekday(.abbreviated)))
        case .weekdayLong: d.formatted(style(.dateTime.weekday(.wide)))
        case .dayMonth: d.formatted(style(.dateTime.month(.abbreviated).day()))
        case .dayMonthLong: d.formatted(style(.dateTime.month(.wide).day()))
        case .dayMonthYear: d.formatted(style(.dateTime.month(.abbreviated).day().year()))
        case .weekdayDayMonth: d.formatted(style(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
        case .weekdayLongDayMonth: d.formatted(style(.dateTime.weekday(.wide).month(.wide).day()))
        case .monthYear: d.formatted(style(.dateTime.month(.abbreviated).year()))
        case .monthShort: d.formatted(style(.dateTime.month(.abbreviated)))
        case .monthLong: d.formatted(style(.dateTime.month(.wide)))
        case .monthLongYear: d.formatted(style(.dateTime.month(.wide).year()))
        case .dateLong: d.formatted(style(.dateTime.month(.wide).day().year()))
        case .year: String(year(d))
        case .full: d.formatted(style(.dateTime.weekday(.wide).month(.wide).day().year().hour().minute()))
        }
    }

    enum Format {
        case time, hourMinute, weekdayShort, weekdayLong, dayMonth, dayMonthLong, dayMonthYear, weekdayDayMonth,
            weekdayLongDayMonth, monthYear, monthShort, monthLong, monthLongYear, dateLong, year, full
    }

    /// "18:42" style using a 24-hour clock regardless of locale (matches mockups).
    static func clock(_ d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func duration(ms: Int) -> String {
        let total = max(0, ms / 1000)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

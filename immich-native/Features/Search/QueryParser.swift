import Foundation

nonisolated struct SearchChip: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        case person(id: String)
        case city
        case country
        case date(gte: Date, lt: Date)
        case type(String)  // "VIDEO" | "IMAGE"
    }
    let kind: Kind
    let label: String
    /// The phrase in the query that produced it (removed from the CLIP text).
    let phrase: String
    var id: String { "\(kind)-\(phrase)" }

    var icon: String {
        switch kind {
        case .person: "person.fill"
        case .city, .country: "mappin"
        case .date: "calendar"
        case .type(let t): t == "VIDEO" ? "video.fill" : "photo"
        }
    }
}

/// Turns "maya beach summer 2025" into chips (Maya, Summer 2025) + CLIP text ("beach").
nonisolated struct QueryParser: Sendable {
    var people: [(id: String, name: String)]
    var cities: [String]
    var countries: [String]
    var now: Date = Date()

    struct Result: Sendable {
        var chips: [SearchChip]
        var remainder: String
    }

    func parse(_ text: String) -> Result {
        var working = " " + text.lowercased() + " "
        var chips: [SearchChip] = []

        func take(_ phrase: String) -> Bool {
            let needle = " " + phrase.lowercased() + " "
            guard let r = working.range(of: needle) else { return false }
            working.replaceSubrange(r, with: " ")
            return true
        }

        // People (longest names first so "Ana Maria" beats "Ana").
        for p in people.filter({ !$0.name.isEmpty }).sorted(by: { $0.name.count > $1.name.count }) {
            if take(p.name) { chips.append(SearchChip(kind: .person(id: p.id), label: p.name, phrase: p.name)) }
        }
        // Dates.
        for (phrase, label, range) in dateCandidates(in: working) {
            if take(phrase) {
                chips.append(SearchChip(kind: .date(gte: range.0, lt: range.1), label: label, phrase: phrase))
            }
        }
        // Places (multi-word first).
        for c in countries.sorted(by: { $0.count > $1.count }) where c.count > 2 {
            if take(c) { chips.append(SearchChip(kind: .country, label: c, phrase: c)) }
        }
        for c in cities.sorted(by: { $0.count > $1.count }) where c.count > 2 {
            if take(c) { chips.append(SearchChip(kind: .city, label: c, phrase: c)) }
        }
        // Types.
        for (w, t, l) in [("videos", "VIDEO", "Videos"), ("video", "VIDEO", "Videos"), ("photos", "IMAGE", "Photos")] {
            if take(w) { chips.append(SearchChip(kind: .type(t), label: l, phrase: w)); break }
        }
        let remainder = working.split(separator: " ").joined(separator: " ")
        return Result(chips: chips, remainder: remainder)
    }

    private static let months = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december",
    ]
    private static let shortMonths = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]
    private static let seasons: [(String, Int, Int)] = [
        ("spring", 3, 3), ("summer", 6, 3), ("autumn", 9, 3), ("fall", 9, 3), ("winter", 12, 3),
    ]

    private func dateCandidates(in text: String) -> [(String, String, (Date, Date))] {
        let cal = LocalClock.calendar
        var out: [(String, String, (Date, Date))] = []
        let words = text.split(separator: " ").map(String.init)
        let thisYear = LocalClock.year(now)
        func monthRange(_ y: Int, _ m: Int, _ count: Int = 1) -> (Date, Date) {
            let s = LocalClock.date(year: y, month: m)
            return (s, cal.date(byAdding: .month, value: count, to: s)!)
        }
        for (i, w) in words.enumerated() {
            let next = i + 1 < words.count ? words[i + 1] : nil
            let nextYear = next.flatMap { Int($0) }.flatMap { (1900...2100).contains($0) ? $0 : nil }
            if let s = Self.seasons.first(where: { $0.0 == w }) {
                let y = nextYear ?? thisYear
                let phrase = nextYear != nil ? "\(w) \(next!)" : w
                out.append((phrase, "\(w.capitalized) \(y)", monthRange(y, s.1, s.2)))
                continue
            }
            if let m = Self.months.firstIndex(of: w) ?? (w.count == 3 ? Self.shortMonths.firstIndex(of: w) : nil),
                w != "may" || nextYear != nil
            {
                let y = nextYear ?? thisYear
                let phrase = nextYear != nil ? "\(w) \(next!)" : w
                out.append((phrase, "\(Self.months[m].capitalized) \(y)", monthRange(y, m + 1)))
                continue
            }
            if w == "christmas" {
                let y = nextYear ?? thisYear
                let phrase = nextYear != nil ? "\(w) \(next!)" : w
                let s = LocalClock.date(year: y, month: 12, day: 20)
                out.append((phrase, "Christmas \(y)", (s, cal.date(byAdding: .day, value: 12, to: s)!)))
                continue
            }
            if let y = Int(w), (1900...2100).contains(y), w.count == 4 {
                let prev = i > 0 ? words[i - 1] : ""
                if Self.months.contains(prev) || Self.seasons.contains(where: { $0.0 == prev }) || prev == "christmas"
                    || Self.shortMonths.contains(prev)
                {
                    continue
                }
                out.append((w, w, (LocalClock.date(year: y), LocalClock.date(year: y + 1))))
            }
        }
        let today = LocalClock.startOfDay(
            LocalClock.local(fromUTC: now, offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600))
        let relative: [(String, String, (Date, Date))] = [
            ("today", "Today", (today, cal.date(byAdding: .day, value: 1, to: today)!)),
            ("yesterday", "Yesterday", (cal.date(byAdding: .day, value: -1, to: today)!, today)),
            ("last week", "Last week", (cal.date(byAdding: .day, value: -7, to: today)!, today)),
            ("last month", "Last month", (cal.date(byAdding: .month, value: -1, to: today)!, today)),
            ("this year", "\(thisYear)", (LocalClock.date(year: thisYear), LocalClock.date(year: thisYear + 1))),
            ("last year", "\(thisYear - 1)", (LocalClock.date(year: thisYear - 1), LocalClock.date(year: thisYear))),
        ]
        for r in relative where text.contains(" \(r.0) ") { out.append(r) }
        return out
    }
}

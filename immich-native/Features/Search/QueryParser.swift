import Foundation

nonisolated struct SearchChip: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        case person(id: String)
        case city
        /// A state or province.
        case state
        case country
        case date(gte: Date, lt: Date)
        /// A season, month or Christmas without a year: that stretch of every year in the library, oldest first.
        case everyYear([Range<Date>])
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
        case .city, .state, .country: "mappin"
        case .date, .everyYear: "calendar"
        case .type(let t): t == "VIDEO" ? "video.fill" : "photo"
        }
    }
}

/// Turns "maya beach summer 2025" into chips (Maya, Summer 2025) + CLIP text ("beach").
nonisolated struct QueryParser: Sendable {
    var people: [(id: String, name: String)]
    var cities: [String]
    var countries: [String]
    var states: [String] = []
    /// The year of the oldest photo in the library; nil when there is no library to ask.
    var firstYear: Int? = nil
    var now: Date = Date()

    struct Result: Sendable {
        var chips: [SearchChip]
        var remainder: String
    }

    func parse(_ text: String) -> Result {
        // Words are compared without the punctuation around them ("Maya, last summer."). What is left keeps its own.
        var words = text.lowercased().split(separator: " ").map { (said: String($0), bare: Self.compared(String($0))) }
        var chips: [SearchChip] = []

        func take(_ phrase: String) -> Bool {
            let taken = phrase.split(separator: " ").map { Self.compared(String($0)) }
            guard !taken.isEmpty, words.count >= taken.count else { return false }
            let found = (0...(words.count - taken.count)).first { start in
                zip(words[start...], taken).allSatisfy { $0.bare == $1 }
            }
            guard let found else { return false }
            words.removeSubrange(found..<(found + taken.count))
            return true
        }

        // People (longest names first so "Ana Maria" beats "Ana").
        for p in people.filter({ !$0.name.isEmpty }).sorted(by: { $0.name.count > $1.name.count }) {
            if take(p.name) { chips.append(SearchChip(kind: .person(id: p.id), label: p.name, phrase: p.name)) }
        }
        // Dates.
        for date in dateCandidates(in: " " + words.map(\.bare).joined(separator: " ") + " ") {
            if take(date.phrase) { chips.append(date) }
        }
        // Places. "New York state" is the state, also where "New York" alone is the city.
        for s in states where s.count > 2 {
            let phrase = "\(s) state"
            if take(phrase) { chips.append(SearchChip(kind: .state, label: s, phrase: phrase)) }
        }
        // The longest names first, so that "New Mexico" isn't Mexico. Of the same name: the country, the city, the state.
        let kinds: [(kind: SearchChip.Kind, names: [String])] = [
            (.country, countries), (.city, cities), (.state, states),
        ]
        let places = kinds.enumerated().flatMap { rank, places in
            places.names.filter { $0.count > 2 }.map { (rank: rank, kind: places.kind, name: $0, length: $0.count) }
        }
        for place in places.sorted(by: { ($1.length, $0.rank) < ($0.length, $1.rank) }) where take(place.name) {
            chips.append(SearchChip(kind: place.kind, label: place.name, phrase: place.name))
        }
        // Types.
        for (w, t, l) in [("videos", "VIDEO", "Videos"), ("video", "VIDEO", "Videos"), ("photos", "IMAGE", "Photos")] {
            if take(w) { chips.append(SearchChip(kind: .type(t), label: l, phrase: w)); break }
        }
        return Result(chips: chips, remainder: words.map(\.said).joined(separator: " "))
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

    private static let counts = [
        "a", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
    ]

    /// A season, a month or Christmas: a stretch of the calendar that comes back every year.
    private struct Recurring {
        var name: String
        var month: Int
        var day = 1
        var length: DateComponents

        /// The one that starts in `year`. A winter ends in the year after.
        func range(startingIn year: Int) -> Range<Date> {
            let start = LocalClock.date(year: year, month: month, day: day)
            return start..<LocalClock.calendar.date(byAdding: length, to: start)!
        }
    }

    private static func recurring(_ word: String) -> Recurring? {
        if let s = seasons.first(where: { $0.0 == word }) {
            return Recurring(name: word, month: s.1, length: DateComponents(month: s.2))
        }
        if let m = months.firstIndex(of: word) ?? (word.count == 3 ? shortMonths.firstIndex(of: word) : nil) {
            return Recurring(name: months[m].capitalized, month: m + 1, length: DateComponents(month: 1))
        }
        if word == "christmas" {
            return Recurring(name: "Christmas", month: 12, day: 20, length: DateComponents(day: 12))
        }
        return nil
    }

    /// The word as it is compared: in small letters, without the punctuation that typing and dictation put around it.
    static func bare(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    /// `bare`, but a word that is only punctuation stays, so that it still stands between the words around it.
    private static func compared(_ word: String) -> String {
        let bare = bare(word)
        return bare.isEmpty ? word.lowercased() : bare
    }

    /// Whether the word names a season, a month or Christmas.
    static func isRecurring(_ word: String) -> Bool { recurring(word) != nil }

    /// The time phrases in `text`, as chips.
    private func dateCandidates(in text: String) -> [SearchChip] {
        let cal = LocalClock.calendar
        var out: [SearchChip] = []
        let words = text.split(separator: " ").map(String.init)
        let thisYear = LocalClock.year(now)
        let today = LocalClock.startOfDay(
            LocalClock.local(fromUTC: now, offsetHours: Double(TimeZone.current.secondsFromGMT()) / 3600))
        func add(_ phrase: String, _ label: String, _ range: Range<Date>) {
            out.append(
                SearchChip(kind: .date(gte: range.lowerBound, lt: range.upperBound), label: label, phrase: phrase))
        }
        func wholeYear(_ y: Int) -> Range<Date> { LocalClock.date(year: y)..<LocalClock.date(year: y + 1) }

        for (i, w) in words.enumerated() {
            let prev = i > 0 ? words[i - 1] : ""
            let next = i + 1 < words.count ? words[i + 1] : nil
            let nextYear = next.flatMap { Int($0) }.flatMap { (1900...2100).contains($0) ? $0 : nil }
            // "may" alone is more often the verb than the month.
            if let span = Self.recurring(w), w != "may" || nextYear != nil || ["every", "last", "this"].contains(prev) {
                let title = span.name.capitalized
                if let y = nextYear {
                    let phrase = prev == "every" ? "every \(w) \(next!)" : "\(w) \(next!)"
                    add(phrase, "\(title) \(y)", span.range(startingIn: y))
                } else if prev == "last" {
                    // The latest one that has ended.
                    var y = thisYear
                    while span.range(startingIn: y).upperBound > today { y -= 1 }
                    add("last \(w)", "\(title) \(y)", span.range(startingIn: y))
                } else if prev == "this" {
                    // In January, "this winter" is the one that began in December.
                    let y = span.range(startingIn: thisYear - 1).contains(today) ? thisYear - 1 : thisYear
                    add("this \(w)", "\(title) \(y)", span.range(startingIn: y))
                } else {
                    var first = min(firstYear ?? thisYear - 19, thisYear)
                    // A winter that began the year before holds the first January and February.
                    let probe = span.range(startingIn: first - 1)
                    if probe.upperBound > LocalClock.date(year: first) { first -= 1 }
                    out.append(
                        SearchChip(
                            kind: .everyYear((first...thisYear).map { span.range(startingIn: $0) }),
                            label: "Every \(span.name)", phrase: prev == "every" ? "every \(w)" : w))
                }
                continue
            }
            if w == "ago", i >= 2, prev == "year" || prev == "years" {
                let count = words[i - 2]
                if let n = Self.counts.firstIndex(of: count).map({ $0 + 1 }) ?? (count == "one" ? 1 : Int(count)),
                    (1...99).contains(n)
                {
                    add("\(count) \(prev) ago", "\(thisYear - n)", wholeYear(thisYear - n))
                }
                continue
            }
            if let y = Int(w), (1900...2100).contains(y), w.count == 4 {
                // A year after a season, month or Christmas belongs to it.
                if Self.recurring(prev) != nil { continue }
                add(w, w, wholeYear(y))
            }
        }
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let relative: [(String, String, Range<Date>)] = [
            ("today", "Today", today..<tomorrow),
            ("yesterday", "Yesterday", yesterday..<today),
            ("last week", "Last week", cal.date(byAdding: .day, value: -7, to: today)!..<today),
            ("last month", "Last month", cal.date(byAdding: .month, value: -1, to: today)!..<today),
            ("this year", "\(thisYear)", wholeYear(thisYear)),
            ("last year", "\(thisYear - 1)", wholeYear(thisYear - 1)),
        ]
        for r in relative where text.contains(" \(r.0) ") { add(r.0, r.1, r.2) }
        return out
    }
}

import Foundation

/// The short lines that accompany spell names across Home layouts.
nonisolated enum SpellSubtitle {
    static let spin = "Land on a random day"
    static let echoes = "Tune in to sounds from your library"
    static let byHeart = "The photos you gave a heart"

    /// The subtitle for a spell, from the data the deck was built with.
    static func text(for spell: SpellID, data: SpellDeckData, today: Date) -> String {
        switch spell {
        case .yearsAgoToday: yearsAgo(groups: data.yearsAgo)
        case .colorOfYear: colorOfYear(palette: data.palette, today: today)
        case .livePortraits: "Now and then one moves."
        case .peopleOverTime: "The faces you photograph most"
        case .lastTrip: data.trip.map { lastTrip($0, photos: data.tripStory?.photoCount) } ?? "Add your first trip"
        case .spin: spin
        case .play: echoes
        case .silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan: standIn(spell)
        }
    }

    /// The stand-in spells' lines (no data needed).
    static func standIn(_ spell: SpellID) -> String {
        switch spell {
        case .silver: byHeart
        case .passport: "Everywhere you've taken photos"
        case .impossibleDay: "A day you never lived, made from your photos."
        case .wideWorld: "Your panoramas, panning"
        case .goldenHour: "Photos from the day's best light"
        case .whereItBegan: "Your very first photo"
        default: ""
        }
    }

    static func yearsAgo(groups: [Spells.YearGroup]) -> String {
        yearsAgo(years: groups.count, photos: groups.reduce(0) { $0 + $1.assets.count })
    }

    static func yearsAgo(years: Int, photos: Int) -> String {
        "\(years) \(years == 1 ? "year" : "years") · \(photoCount(photos))"
    }

    static func photoCount(_ count: Int) -> String { "\(count) \(count == 1 ? "photo" : "photos")" }

    /// The day's photos, or its videos when it has no photos.
    static func spinCount(_ day: SpinRules.Day) -> String {
        guard day.photoCount == 0 else { return photoCount(day.photoCount) }
        return "\(day.assets.count) \(day.assets.count == 1 ? "video" : "videos")"
    }

    /// The largest whole calendar unit since the tile's day, measured in wall-clock dates.
    static func spinAge(_ date: Date, today: Date) -> String {
        let start = LocalClock.startOfDay(date)
        let end = LocalClock.startOfDay(today)
        guard start < end else { return "Today" }
        let age = LocalClock.calendar.dateComponents([.year, .month, .day], from: start, to: end)
        let days = age.day ?? 0
        for (count, unit) in [(age.year ?? 0, "year"), (age.month ?? 0, "month"), (days / 7, "week"), (days, "day")]
            where count > 0 {
            return "\(count) \(unit)\(count == 1 ? "" : "s") ago"
        }
        return "Today"
    }

    /// The Bento Palette card's line: how many photos and videos this year has so far.
    static func paletteLine(palette: SpellPalette?, today: Date) -> String {
        guard let stats = palette?.stats else { return String(LocalClock.year(today)) }
        return "\(stats.count.formatted()) \(stats.count == 1 ? "photo" : "photos")"
    }

    /// The year's first, as the Palette page words it.
    static func yearFirst(_ first: SpellPalette.YearFirst) -> String {
        switch first {
        case .newCountry(let country): "First time in \(country)"
        case .change(let previousYear, let percent): "\(percent >= 0 ? "+" : "")\(percent.formatted())% vs \(previousYear)"
        }
    }

    static func colorOfYear(palette: SpellPalette?, today: Date) -> String {
        let first = palette?.months.firstIndex { if case .painted = $0 { true } else { false } }
        guard let first, first > 0 else { return String(LocalClock.year(today)) }
        return "Since \(LocalClock.calendar.shortMonthSymbols[first])"
    }

    static func lastTrip(_ trip: SavedTrip, photos: Int? = nil) -> String {
        "\(trip.label) · \(photoCount(photos ?? 0))"
    }

    /// The Bento Trips card's line: "Porto · 3 days", "Porto · day 2" while away, "Porto · 3 years ago" for an old trip.
    static func tripLine(_ story: TripStory.Saved, today: Date) -> String {
        if (story.trip.startDay...story.trip.endDay).contains(LocalClock.dayKey(today)) {
            return "\(story.name) · day \(LocalClock.daysBetween(story.trip.start, today) + 1)"
        }
        let years = LocalClock.calendar.dateComponents([.year], from: story.trip.end, to: today).year ?? 0
        if years > 0 { return "\(story.name) · \(years) \(years == 1 ? "year" : "years") ago" }
        return "\(story.name) · \(story.trip.days) \(story.trip.days == 1 ? "day" : "days")"
    }
}

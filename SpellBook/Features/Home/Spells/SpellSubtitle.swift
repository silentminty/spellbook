import Foundation

/// The short lines that accompany spell names, on the tiles and the spell pages.
nonisolated enum SpellSubtitle {
    /// The line under a stand-in spell's name (no data needed).
    static func standIn(_ spell: SpellID) -> String {
        switch spell {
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

    /// "Laughter · 2021", for the Echoes tile and the Table's radio.
    static func echoes(sound: String, year: Int) -> String {
        "\(sound.prefix(1).uppercased())\(sound.dropFirst()) · \(String(year))"
    }

    static func favorites(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "favorite" : "favorites")" }

    static func firstName(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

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
        case .change(let previousYear, let percent):
            "\(percent >= 0 ? "+" : "")\(percent.formatted())% vs \(previousYear)"
        }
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

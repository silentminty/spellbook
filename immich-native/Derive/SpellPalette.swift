import Foundation

/// A year of Palette data derived from the library index. Safe to build off the main actor.
nonisolated struct SpellPalette: Equatable, Sendable {
    enum Month: Equatable, Sendable {
        case painted(PaintedMonth)
        case empty
        case ahead
    }

    struct PaintedMonth: Equatable, Sendable {
        /// Newest capture first.
        let assets: [Asset]
        var count: Int { assets.count }
        let favoriteCount: Int
        let topCities: [String]
        let standout: Standout
    }

    struct Standout: Equatable, Sendable {
        enum Reason: Equatable, Sendable {
            case favorite
            case busiestDay(Date)
            case newest
        }

        let asset: Asset
        let reason: Reason
        /// Three swatches, in 0xRRGGBB.
        let colors: [UInt32]
    }

    struct Day: Equatable, Sendable {
        /// Local midnight, represented in the LocalClock calendar.
        let date: Date
        let count: Int
    }

    enum YearFirst: Equatable, Sendable {
        case newCountry(String)
        case change(previousYear: Int, percent: Int)
    }

    struct Stats: Equatable, Sendable {
        let photoCount: Int
        let videoCount: Int
        var count: Int { photoCount + videoCount }
        let videoDurationMs: Int
        let favoriteCount: Int
        let cityCount: Int
        let countryCount: Int
        let busiestDay: Day?
        let longestStreak: Int
        let first: YearFirst?
    }

    let year: Int
    /// January to December, indexed from zero.
    let months: [Month]
    let stats: Stats
    /// Years available to browse, newest first.
    let availableYears: [Int]

    static let neutralColors: [UInt32] = [0xA29A90, 0xB8AEA3, 0xD0C6BB]

    static func build(_ assets: [Asset], year: Int, today: Date) -> SpellPalette {
        let todayKey = LocalClock.dayKey(today)
        let currentYear = todayKey / 10_000
        let lastMonth = year < currentYear ? 12 : (year == currentYear ? (todayKey / 100) % 100 : 0)
        let comparisonEnd = year < currentYear ? 1231 : todayKey % 10_000
        var buckets = Array(repeating: MonthBucket(), count: 12)
        var years: Set<Int> = []
        var earlierCountries: Set<String> = []
        var cities: Set<String> = []
        var firstCaptureByCountry: [String: Date] = [:]
        var photoCount = 0, videoCount = 0, videoDurationMs = 0
        var currentSpanCount = 0, previousSpanCount = 0

        for photos in LibraryOrder.days(assets) {
            let day = photos.key
            let captureYear = day / 10_000
            let month = (day / 100) % 100
            let monthDay = day % 10_000
            for asset in photos.assets where !asset.isTrashed {
                let localDate = asset.localDate
                if captureYear <= currentYear { years.insert(captureYear) }

                if captureYear < year {
                    if let country = asset.country, !country.isEmpty { earlierCountries.insert(country) }
                    if captureYear == year - 1 && monthDay <= comparisonEnd { previousSpanCount += 1 }
                }
                guard captureYear == year, month <= lastMonth else { continue }

                buckets[month - 1].days[day, default: []].append(asset)
                if asset.isFavorite { buckets[month - 1].favoriteCount += 1 }
                if let city = asset.city, !city.isEmpty {
                    buckets[month - 1].cities[city, default: 0] += 1
                    cities.insert(city)
                }
                if let country = asset.country, !country.isEmpty {
                    firstCaptureByCountry[country] = min(localDate, firstCaptureByCountry[country] ?? localDate)
                }
                if asset.isVideo {
                    videoCount += 1
                    videoDurationMs += max(0, asset.durationMs ?? 0)
                } else {
                    photoCount += 1
                }
                if monthDay <= comparisonEnd { currentSpanCount += 1 }
            }
        }

        let first: YearFirst?
        if let country = firstCaptureByCountry.lazy.filter({ !earlierCountries.contains($0.key) }).min(by: {
            $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key
        })?.key {
            first = .newCountry(country)
        } else if currentSpanCount > 0, previousSpanCount > 0 {
            let percent = Double(currentSpanCount - previousSpanCount) / Double(previousSpanCount) * 100
            first = .change(previousYear: year - 1, percent: Int(percent.rounded()))
        } else {
            first = nil
        }

        let days = buckets.flatMap { $0.days.map { (key: $0.key, count: $0.value.count) } }
        let busiestDay = days.min(by: { busier($0, $1) }).map {
            Day(date: LocalClock.dateFromDayKey($0.key), count: $0.count)
        }
        let stats = Stats(photoCount: photoCount, videoCount: videoCount, videoDurationMs: videoDurationMs,
                          favoriteCount: buckets.reduce(0) { $0 + $1.favoriteCount },
                          cityCount: cities.count, countryCount: firstCaptureByCountry.count, busiestDay: busiestDay,
                          longestStreak: longestStreak(days.map(\.key)), first: first)
        let months = buckets.enumerated().map { index, bucket in
            index < lastMonth ? bucket.month : .ahead
        }
        return SpellPalette(year: year, months: months, stats: stats, availableYears: years.sorted(by: >))
    }

    private struct MonthBucket {
        var days: [Int: [Asset]] = [:]
        var favoriteCount = 0
        var cities: [String: Int] = [:]

        var month: Month {
            let assets = days.values.flatMap { $0 }.sorted(by: Spells.capturesNewestFirst)
            guard let newest = assets.first else { return .empty }
            let topCities = cities.sorted {
                $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
            }.prefix(2).map(\.key)
            let pick = standout(in: assets, newest: newest)
            return .painted(PaintedMonth(assets: assets, favoriteCount: favoriteCount,
                                         topCities: topCities, standout: pick))
        }

        private func standout(in assets: [Asset], newest: Asset) -> Standout {
            if let favorite = SpellPalette.mostColorful(assets.lazy.filter(\.isFavorite)) {
                return SpellPalette.swatches(for: favorite, reason: .favorite)
            }

            // If a busy day has no usable thumbnails, keep looking in the same month.
            let ranked = days.sorted { SpellPalette.busier(($0.key, $0.value.count), ($1.key, $1.value.count)) }
            for (day, captures) in ranked {
                if let pick = SpellPalette.mostColorful(captures.sorted(by: Spells.capturesNewestFirst)) {
                    return SpellPalette.swatches(for: pick, reason: .busiestDay(LocalClock.dateFromDayKey(day)))
                }
            }
            return Standout(asset: newest, reason: .newest, colors: SpellPalette.neutralColors)
        }
    }

    /// Candidates are newest first, so an equal score keeps the earlier pick.
    private static func mostColorful(_ assets: some Sequence<Asset>) -> Asset? {
        var best: Asset?
        var bestScore = Double.infinity
        for asset in assets {
            guard let hash = asset.thumbhash, let score = Palette.greynessIfDecodable(thumbhash: hash),
                  score < bestScore else { continue }
            if score == 0 { return asset }
            best = asset
            bestScore = score
        }
        return best
    }

    private static func swatches(for asset: Asset, reason: Standout.Reason) -> Standout {
        let colors = asset.thumbhash.flatMap { Thumbhash.decode(base64: $0) }.map { Palette.photoColors($0) }
        return Standout(asset: asset, reason: reason, colors: colors ?? neutralColors)
    }

    private static func busier(_ lhs: (key: Int, count: Int), _ rhs: (key: Int, count: Int)) -> Bool {
        lhs.count != rhs.count ? lhs.count > rhs.count : lhs.key > rhs.key
    }

    private static func longestStreak(_ days: [Int]) -> Int {
        var nextDay: Date?
        var longest = 0, streak = 0
        for key in days.sorted() {
            let date = LocalClock.dateFromDayKey(key)
            streak = date == nextDay ? streak + 1 : 1
            longest = max(longest, streak)
            nextDay = LocalClock.calendar.date(byAdding: .day, value: 1, to: date)
        }
        return longest
    }
}

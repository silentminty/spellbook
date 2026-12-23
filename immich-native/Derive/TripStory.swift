import Foundation

// The Last trip spell's rules (docs/spells/last-trip.md): which trips count, which one Home shows,
// and a trip told day by day. Plain values in and out, no networking and no UI.

/// Which of the library's trips the spell tells, and which one is "last".
nonisolated enum LastTrip {
    /// A day out needs this many photos, so a stray shot on the road doesn't count.
    static let dayOutMinimumPhotos = 10
    /// Longer than this is a move, not a trip.
    static let longestTripDays = 60
    /// Somewhere visited more often than this in a year is a second home, not a trip.
    static let visitsPerYearLimit = 6
    static let samePlaceKm = 25.0
    static let recentDays = 365

    /// The trips the spell can tell, newest first: overnight trips, and days out with enough photos.
    static func browsable(_ trips: [Trip], assets: [Asset]) -> [Trip] {
        let candidates = trips.filter { $0.days <= longestTripDays }
        let daysOut = Set(candidates.lazy.filter { $0.days == 1 && $0.assetIDs.count < dayOutMinimumPhotos }.map(\.startDay))
        // Photos without a location count toward a day out too.
        var unlocated: [Int: Int] = [:]
        if !daysOut.isEmpty {
            for asset in assets where asset.coordinate == nil && !asset.isTrashed {
                let key = LocalClock.dayKey(asset.localDate)
                if daysOut.contains(key) { unlocated[key, default: 0] += 1 }
            }
        }
        return candidates.filter { trip in
            guard trip.days > 1 || trip.assetIDs.count + unlocated[trip.startDay, default: 0] >= dayOutMinimumPhotos else { return false }
            return !isRegularPlace(trip, among: trips)
        }
        .sorted { $0.startDay > $1.startDay }
    }

    /// True when some year that includes this trip has more than `visitsPerYearLimit` visits to the same place.
    private static func isRegularPlace(_ trip: Trip, among trips: [Trip]) -> Bool {
        // Days from this trip to each visit; this trip itself is 0.
        let visits = trips.filter { $0.center.distanceKm(to: trip.center) <= samePlaceKm }
            .map { daysBetween(trip.start, $0.start) }.sorted()
        return zip(visits, visits.dropFirst(visitsPerYearLimit)).contains { first, last in
            first <= 0 && last >= 0 && last - first <= recentDays
        }
    }

    /// Home's trip: the newest overnight trip of the last year, else the newest day out of the last year,
    /// else the newest older trip.
    static func pick(_ browsable: [Trip], today: Date) -> Trip? {
        let recent = browsable.filter { daysBetween($0.end, today) <= recentDays }
        return recent.first { $0.days > 1 } ?? recent.first ?? browsable.first
    }

    static func daysBetween(_ from: Date, _ to: Date) -> Int {
        LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(from), to: LocalClock.startOfDay(to)).day ?? 0
    }
}

/// One trip, day by day.
nonisolated struct TripStory: Hashable, Sendable {
    struct Day: Hashable, Sendable, Identifiable {
        /// 1 is the first day of the trip. Days without photos leave a gap in the numbers.
        let number: Int
        let dayKey: Int
        let place: String?
        let point: GeoPoint
        let cover: Asset
        /// Oldest first.
        let assets: [Asset]

        var id: Int { dayKey }
        var date: Date { LocalClock.dateFromDayKey(dayKey) }
    }

    let trip: Trip
    let name: String
    let days: [Day]
    /// The way through the trip's located photos, oldest first.
    let route: [GeoPoint]
    /// Which day of the trip today is, while it is still going on.
    let ongoingDay: Int?

    var assets: [Asset] { days.flatMap(\.assets) }
    var photoCount: Int { days.reduce(0) { $0 + $1.assets.count } }

    /// Everything taken from the first to the last photo away from home, with or without a location.
    /// Photos located near home don't belong to the trip.
    static func build(_ trip: Trip, assets library: [Asset], today: Date) -> TripStory? {
        let ids = Set(trip.assetIDs)
        let located = library.filter { ids.contains($0.id) && !$0.isTrashed && $0.coordinate != nil }.sorted(by: oldestFirst)
        guard let first = located.first, let last = located.last else { return nil }
        let window = first.fileCreatedAt...last.fileCreatedAt
        let unlocated = library.filter { $0.coordinate == nil && !$0.isTrashed && window.contains($0.fileCreatedAt) }
        let all = (located + unlocated).sorted(by: oldestFirst)

        let byDay = Dictionary(grouping: all) { LocalClock.dayKey($0.localDate) }
        var point = Spells.geoPoint(first)
        var days: [Day] = []
        for key in byDay.keys.sorted() {
            guard let assets = byDay[key], let cover = cover(of: assets) else { continue }
            // A day without any location stands where the day before it did.
            point = (Spells.geoPoint(cover) ?? middle(of: assets)) ?? point
            guard let point else { continue }
            days.append(Day(number: LastTrip.daysBetween(trip.start, LocalClock.dateFromDayKey(key)) + 1, dayKey: key,
                            place: mostCommon(assets.compactMap(\.city)), point: point, cover: cover, assets: assets))
        }
        let newest = library.lazy.filter { !$0.isTrashed }.max(by: oldestFirst)
        let stillAway = newest?.id == all.last?.id && (0...1).contains(LastTrip.daysBetween(trip.end, today))
        return TripStory(trip: trip, name: name(of: trip, located: located), days: days, route: located.compactMap(Spells.geoPoint),
                         ongoingDay: stillAway ? LastTrip.daysBetween(trip.start, today) + 1 : nil)
    }

    /// The city when most of the trip was there, otherwise the country.
    private static func name(of trip: Trip, located: [Asset]) -> String {
        let cities = located.compactMap(\.city)
        guard let top = mostCommon(cities) else { return trip.name }
        let share = Double(cities.count { $0 == top }) / Double(cities.count)
        return share >= 0.6 ? top : trip.country ?? top
    }

    /// The newest favorite, otherwise the middle photo of the day's busiest hour. Videos only when there is nothing else.
    static func cover(of assets: [Asset]) -> Asset? {
        let photos = assets.contains(where: \.isImage) ? assets.filter(\.isImage) : assets
        if let favorite = photos.last(where: \.isFavorite) { return favorite }
        let hours = Dictionary(grouping: photos) { LocalClock.hour($0.localDate) }
        let busiest = hours.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.value
        return busiest.map { $0[$0.count / 2] }
    }

    /// The photo location nearest the middle of the day's locations.
    private static func middle(of assets: [Asset]) -> GeoPoint? {
        let points = assets.compactMap(Spells.geoPoint)
        guard !points.isEmpty else { return nil }
        let center = GeoPoint(lat: points.reduce(0) { $0 + $1.lat } / Double(points.count),
                              lon: points.reduce(0) { $0 + $1.lon } / Double(points.count))
        return points.min { $0.distanceKm(to: center) < $1.distanceKm(to: center) }
    }

    private static func mostCommon(_ names: [String]) -> String? {
        var counts: [String: Int] = [:]
        for name in names where !name.isEmpty { counts[name, default: 0] += 1 }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    private static func oldestFirst(_ a: Asset, _ b: Asset) -> Bool {
        a.fileCreatedAt != b.fileCreatedAt ? a.fileCreatedAt < b.fileCreatedAt : a.id < b.id
    }
}

nonisolated extension TripStory {
    /// Saved dates may have no map location or eligible cover, including an entire trip.
    struct Saved: Sendable {
        struct Day: Sendable {
            let dayKey: Int
            let number: Int
            let assets: [Asset]
            let place: String?
            let point: GeoPoint?
            let cover: Asset?
        }
        let trip: SavedTrip
        let days: [Day]
        let parts: [TripSuggestions.Part]
        let friends: [Asset]
        let route: [GeoPoint]
        let planeIDs: Set<String>
        let unplacedCount: Int
        var assets: [Asset] { days.flatMap(\.assets) + friends }
    }

    @concurrent static func build(_ trip: SavedTrip, library: TripSuggestions.Library,
                                  states: PlaceStates.Table = [:]) async -> Saved {
        let keys = library.byDay.keys.sorted()
        let inside = keys.filter { $0 >= trip.startDay && $0 <= trip.endDay }.flatMap { library.byDay[$0] ?? [] }
        let eligible = TripSuggestions.boundaryFiltered(inside, start: trip.startDay, end: trip.endDay, library: library)
        let plane = TripSuggestions.planeIDs(in: eligible, library: library)
        let included = eligible.filter {
            trip.addedAssetIDs.contains($0.id) || ((trip.includesUnplaced || $0.coordinate != nil)
                                                   && (trip.includesPlane || !plane.contains($0.id)))
        }
        let ground = included.filter { !plane.contains($0.id) && $0.coordinate != nil }.sorted(by: TripSuggestions.chronological)
        let friends: [Asset] = trip.addedAssetIDs.isEmpty ? [] : keys.filter { $0 > trip.endDay }.flatMap { key in
            (library.byDay[key] ?? []).filter { trip.addedAssetIDs.contains($0.id) }
        }
        let grouped = Dictionary(grouping: included) { LocalClock.dayKey($0.localDate) }
        let first = LocalClock.dateFromDayKey(trip.startDay)
        let days = grouped.keys.sorted().map { key in
            let assets = grouped[key]!
            let onGround = assets.filter { !plane.contains($0.id) }
            let cover = cover(of: onGround)
            return Saved.Day(dayKey: key, number: LastTrip.daysBetween(first, LocalClock.dateFromDayKey(key)) + 1,
                             assets: assets, place: mostCommon(onGround.compactMap(\.city)),
                             point: cover.flatMap(Spells.geoPoint) ?? middle(of: onGround), cover: cover)
        }
        return Saved(trip: trip, days: days, parts: TripSuggestions.parts(of: ground, states: states), friends: friends,
                     route: ground.compactMap(Spells.geoPoint), planeIDs: plane, unplacedCount: eligible.count { $0.coordinate == nil })
    }
}

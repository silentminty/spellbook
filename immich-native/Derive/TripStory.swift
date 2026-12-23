import Foundation

nonisolated enum TripStory {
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
}

nonisolated extension TripStory {
    /// Saved dates may have no map location or eligible cover, including an entire trip.
    struct Saved: Sendable {
        struct Day: Sendable, Identifiable {
            var id: Int { dayKey }
            var date: Date { LocalClock.dateFromDayKey(dayKey) }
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
        /// The day of each point on the route.
        let routeDays: [Int]
        let planeIDs: Set<String>
        let unplacedCount: Int
        let pinDays: [Int]
        var photoCount: Int { days.reduce(friends.count) { $0 + $1.assets.count } }
        var name: String { trip.name }
        var assets: [Asset] { days.flatMap(\.assets) + friends }
    }

    /// The date window is independent of both switches, but not of the photos added or taken out by hand. Keep it while checking a trip.
    struct Window: Sendable {
        let eligible: [Asset]
        let plane: Set<String>
        let friends: [Asset]
        let parts: [TripSuggestions.Part]
        let route: [GeoPoint]
        /// The day of each point on the route.
        let routeDays: [Int]
        let unplacedCount: Int
    }

    /// One day's photos in the trip sheets' grids.
    struct PhotoDay: Sendable, Identifiable, Equatable {
        let dayKey: Int
        let assets: [Asset]
        var id: Int { dayKey }
    }

    /// Photos without a place dated in the week after the trip and not in another trip. Earlier picks always
    /// stay in the list, so they can be taken out again after the dates change.
    @concurrent static func friendDays(for trip: SavedTrip, others: [SavedTrip], library: TripSuggestions.Library) async -> [PhotoDay] {
        let others = others.filter { $0.id != trip.id }
        let taken = others.reduce(into: Set<String>()) { $0.formUnion($1.addedAssetIDs) }
        let week = Set((1...7).compactMap { LocalClock.calendar.date(byAdding: .day, value: $0, to: trip.end).map(LocalClock.dayKey) })
        let keys = trip.addedAssetIDs.isEmpty ? Array(week) : library.byDay.keys.filter { $0 > trip.endDay }
        return keys.sorted().compactMap { key in
            let covering = others.filter { $0.includesUnplaced && ($0.startDay...$0.endDay).contains(key) }
            let assets = (library.byDay[key] ?? []).filter {
                trip.addedAssetIDs.contains($0.id) || (week.contains(key) && $0.coordinate == nil && !taken.contains($0.id)
                                                           && isFree($0, of: covering))
            }
            return assets.isEmpty ? nil : PhotoDay(dayKey: key, assets: assets)
        }
    }

    private static func isFree(_ asset: Asset, of covering: [SavedTrip]) -> Bool {
        covering.allSatisfy { $0.removedAssetIDs.contains(asset.id) }
    }

    /// Everything the dates and switches bring in, including photos taken out, to choose from.
    @concurrent static func choices(for trip: SavedTrip, library: TripSuggestions.Library) async -> [PhotoDay] {
        var whole = trip
        whole.removedAssetIDs = []
        return await build(whole, library: library).days.map { PhotoDay(dayKey: $0.dayKey, assets: $0.assets) }
    }

    @concurrent static func window(for trip: SavedTrip, library: TripSuggestions.Library,
                                   states: PlaceStates.Table = [:]) async -> Window {
        let keys = library.byDay.keys.sorted()
        let inside = keys.filter { $0 >= trip.startDay && $0 <= trip.endDay }.flatMap { library.byDay[$0] ?? [] }
        let eligible = TripSuggestions.boundaryFiltered(inside, start: trip.startDay, end: trip.endDay, library: library)
            .filter { !trip.removedAssetIDs.contains($0.id) }
        let plane = TripSuggestions.planeIDs(in: eligible, library: library)
        let friends: [Asset] = trip.addedAssetIDs.isEmpty ? [] : keys.filter { $0 > trip.endDay }.flatMap { key in
            (library.byDay[key] ?? []).filter { trip.addedAssetIDs.contains($0.id) }
        }
        let ground = eligible.filter { !plane.contains($0.id) && $0.coordinate != nil }.sorted(by: TripSuggestions.chronological)
        let onRoute = ground.filter { Spells.geoPoint($0) != nil }
        return Window(eligible: eligible, plane: plane, friends: friends, parts: TripSuggestions.parts(of: ground, states: states),
                      route: onRoute.compactMap(Spells.geoPoint), routeDays: onRoute.map { LocalClock.dayKey($0.localDate) },
                      unplacedCount: eligible.count { $0.coordinate == nil })
    }

    /// The photos that put each trip on a map: with a place, and not from the plane or from home on the first and last day.
    @concurrent static func mapPhotoIDs(for trips: [SavedTrip], assets: [Asset]) async -> [UUID: Set<String>] {
        guard !trips.isEmpty else { return [:] }
        let library = await TripSuggestions.prepare(assets)
        var ids: [UUID: Set<String>] = [:]
        for trip in trips { ids[trip.id] = Set(await window(for: trip, library: library).parts.flatMap(\.assets).map(\.id)) }
        return ids
    }

    @concurrent static func build(_ trip: SavedTrip, library: TripSuggestions.Library,
                                  states: PlaceStates.Table = [:]) async -> Saved {
        await build(trip, window: window(for: trip, library: library, states: states))
    }

    @concurrent static func build(_ trip: SavedTrip, window: Window) async -> Saved {
        let plane = window.plane
        let included = window.eligible.filter {
            trip.addedAssetIDs.contains($0.id) || ((trip.includesUnplaced || $0.coordinate != nil)
                                                   && (trip.includesPlane || !plane.contains($0.id)))
        }
        let grouped = Dictionary(grouping: included) { LocalClock.dayKey($0.localDate) }
        let first = LocalClock.dateFromDayKey(trip.startDay)
        let days = grouped.keys.sorted().map { key in
            let assets = grouped[key]!
            let onGround = assets.filter { !plane.contains($0.id) }
            let cover = cover(of: onGround)
            return Saved.Day(dayKey: key, number: LocalClock.daysBetween(first, LocalClock.dateFromDayKey(key)) + 1,
                             assets: assets, place: mostCommon(onGround.compactMap(\.city)),
                             point: cover.flatMap(Spells.geoPoint) ?? middle(of: onGround), cover: cover)
        }
        return Saved(trip: trip, days: days, parts: window.parts, friends: window.friends,
                     route: window.route, routeDays: window.routeDays, planeIDs: plane, unplacedCount: window.unplacedCount,
                     pinDays: days.indices.filter { days[$0].point != nil })
    }
}

nonisolated extension TripStory.Saved.Day {
    var accessibilityLabel: String {
        ["Day \(number)", place, LocalClock.string(date, .weekdayDayMonth), SpellSubtitle.photoCount(assets.count)]
            .compactMap(\.self).joined(separator: ", ")
    }
}

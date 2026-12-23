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
        let planeIDs: Set<String>
        let unplacedCount: Int
        let pinDays: [Int]
        var photoCount: Int { days.reduce(friends.count) { $0 + $1.assets.count } }
        var name: String { trip.name }
        var assets: [Asset] { days.flatMap(\.assets) + friends }
    }

    /// The date window is independent of both switches. Keep it while checking a trip.
    struct Window: Sendable {
        let eligible: [Asset]
        let plane: Set<String>
        let friends: [Asset]
        let parts: [TripSuggestions.Part]
        let route: [GeoPoint]
        let unplacedCount: Int
    }

    @concurrent static func window(for trip: SavedTrip, library: TripSuggestions.Library,
                                   states: PlaceStates.Table = [:]) async -> Window {
        let keys = library.byDay.keys.sorted()
        let inside = keys.filter { $0 >= trip.startDay && $0 <= trip.endDay }.flatMap { library.byDay[$0] ?? [] }
        let eligible = TripSuggestions.boundaryFiltered(inside, start: trip.startDay, end: trip.endDay, library: library)
        let plane = TripSuggestions.planeIDs(in: eligible, library: library)
        let friends: [Asset] = trip.addedAssetIDs.isEmpty ? [] : keys.filter { $0 > trip.endDay }.flatMap { key in
            (library.byDay[key] ?? []).filter { trip.addedAssetIDs.contains($0.id) }
        }
        let ground = eligible.filter { !plane.contains($0.id) && $0.coordinate != nil }.sorted(by: TripSuggestions.chronological)
        return Window(eligible: eligible, plane: plane, friends: friends, parts: TripSuggestions.parts(of: ground, states: states),
                      route: ground.compactMap(Spells.geoPoint), unplacedCount: eligible.count { $0.coordinate == nil })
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
                     route: window.route, planeIDs: plane, unplacedCount: window.unplacedCount,
                     pinDays: days.indices.filter { days[$0].point != nil })
    }
}

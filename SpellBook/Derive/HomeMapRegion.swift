/// What the map of possible homes shows: all of them, with some room around.
nonisolated struct HomeMapRegion: Equatable {
    var center: GeoPoint
    var latitudeSpan: Double
    var longitudeSpan: Double

    /// Degrees. One place, or places close together, still show their surroundings.
    static let minimumSpan = 0.5
    static let room = 1.6

    /// Nil without any place.
    init?(_ points: [GeoPoint]) {
        let latitudes = points.map(\.lat)
        let longitudes = points.map(\.lon).sorted()
        guard let south = latitudes.min(), let north = latitudes.max(), let first = longitudes.first,
            let last = longitudes.last
        else { return nil }
        // The widest stretch of longitude without a place is left out, also when that isn't the 180° meridian.
        var gap = first + 360 - last
        var west = first
        for (a, b) in zip(longitudes, longitudes.dropFirst()) where b - a > gap {
            gap = b - a
            west = b
        }
        let width = 360 - gap
        var middle = west + width / 2
        if middle >= 180 { middle -= 360 }
        let latitude = (south + north) / 2
        center = GeoPoint(lat: latitude, lon: middle)
        // A map can't reach past a pole.
        latitudeSpan = min(max(Self.minimumSpan, (north - south) * Self.room), 2 * (90 - abs(latitude)), 170)
        longitudeSpan = min(max(Self.minimumSpan, width * Self.room), 360)
    }
}

import CoreGraphics
import Foundation
import simd

/// The Atlas spell's rules use located timeline photos and videos, with wall-clock capture dates.
nonisolated enum Atlas {
    static let lightSpacing = 14.0
    static let photoSpacing = 62.0
    /// From here an iPhone page is about 60 km wide: close enough for a city to be the title despite a few strays.
    static let cityScale = 40_000.0
    static let hitRadius = 22.0
    static let splitDuration = 0.4
    static let earthRadius = 6_371_000.0
    static let spotChord = chord(forRadians: 25 / earthRadius)
    static let topLevel = level(at: AtlasCamera.wholeEarthScale, spacing: photoSpacing)
    static let openingLevel = level(at: AtlasCamera.wholeEarthScale)
    static let tileLevel = level(at: lightSpacing * earthRadius / 100_000)

    static func chord(forRadians angle: Double) -> Double { 2 * sin(angle / 2) }

    static func scale(at level: Int) -> Double {
        AtlasCamera.streetScale / exp2(Double(level) / 2)
    }

    static func level(at scale: Double, spacing: Double = lightSpacing) -> Int {
        max(0, Int(floor(2 * log2(AtlasCamera.streetScale / scale * spacing / lightSpacing) + 1e-10)))
    }

    static func location(of asset: Asset) -> GeoPoint? {
        guard !asset.isTrashed,
            let lat = asset.latitude, let lon = asset.longitude, lat != 0 || lon != 0,
            (-90...90).contains(lat), (-180...180).contains(lon)
        else { return nil }
        return GeoPoint(lat: lat, lon: AtlasProjection.wrappedLongitude(lon))
    }

    static func availability(count: Int) -> SpellAvailability {
        count > 0 ? .available : .unavailable("Needs a photo with a location")
    }

    static func availability(assets: [Asset]) -> SpellAvailability {
        availability(count: assets.contains { location(of: $0) != nil } ? 1 : 0)
    }

    struct Light: Identifiable, Sendable {
        let id: Int
        let position: CGPoint
        let opacity: Double
        let count: Int

        func diameter(at scale: Double) -> Double { diameter(growth: Atlas.lightGrowth(at: scale)) }

        func diameter(growth: Double) -> Double { (5 + 4 * log10(Double(count) + 1)) * growth }
    }

    static func lightGrowth(at scale: Double) -> Double {
        let zoom = min(
            1,
            max(0, log(scale / AtlasCamera.wholeEarthScale) / log(AtlasCamera.mapStart / AtlasCamera.wholeEarthScale)))
        let street = min(
            1, max(0, log(scale / AtlasCamera.mapStart) / log(AtlasCamera.streetScale / AtlasCamera.mapStart)))
        return (1 + 1.4 * zoom) * (1 + 0.7 * street)
    }

    struct RoundPhoto: Identifiable, Sendable {
        let light: Light
        let asset: Asset
        let diameter: Double
        /// The city's name, only on its biggest circle. Nil when the page's title already names the city.
        let place: String?
        /// The number on the rim. Nil for a single photo.
        var badge: String? { light.count > 1 ? light.count.formatted(.number.notation(.compactName)) : nil }
        var id: Int { light.id }
    }

    static func roundPhotoOpacity(at scale: Double) -> Double {
        AtlasPage.smooth((scale / AtlasCamera.wholeEarthScale - 1.3) / 0.5)
    }

    /// Draw the largest visible photo groups first, giving each accepted circle its full space.
    static func roundPhotos(
        in library: Library, camera: AtlasCamera, viewport: CGRect, insideOneCity: Bool = false,
        magnification: Double = 1
    ) -> [RoundPhoto] {
        let initialScale = 1.8 * AtlasCamera.wholeEarthScale
        let progress = min(1, max(0, log(camera.scale / initialScale) / log(AtlasCamera.mapStart / initialScale)))
        let limit = 4 + Int(18 * progress)
        let lights = library.visible(camera: camera, in: viewport, spacing: photoSpacing / magnification, atPhoto: true)
            .sorted {
                $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id
            }
        let named = camera.scale >= 2 * AtlasCamera.wholeEarthScale && !insideOneCity
        var names: Set<Place> = []
        var photos: [RoundPhoto] = []
        for light in lights {
            let diameter = 36 + 30 * progress
            guard
                photos.allSatisfy({ photo in
                    let x = photo.light.position.x - light.position.x, y = photo.light.position.y - light.position.y
                    let separation = (photo.diameter + diameter) / 2
                    return hypot(x, y) * magnification >= separation
                })
            else { continue }
            let asset = library.representative(in: light.id)
            let place = Place(asset)
            let name = named && names.insert(place).inserted ? place.city ?? place.country : nil
            photos.append(RoundPhoto(light: light, asset: asset, diameter: diameter, place: name))
            if photos.count == limit { break }
        }
        return photos
    }

    static func hit(at point: CGPoint, in lights: [Light]) -> Light? {
        var nearest: Light?
        var distance = hitRadius * hitRadius
        for light in lights {
            let x = light.position.x - point.x, y = light.position.y - point.y
            let squared = x * x + y * y
            if squared < distance || (squared == distance && light.id < (nearest?.id ?? .max)) {
                nearest = light
                distance = squared
            }
        }
        return nearest
    }

    struct PhotoHit: Sendable {
        let light: Light
        let radius: Double
    }

    /// A visible circle is above its neighboring lights. Beyond its rim, use the nearest center within 22 points.
    static func hit(at point: CGPoint, lights: [Light], photos: [PhotoHit]) -> (light: Light, isPhoto: Bool)? {
        func distance(to light: Light) -> Double {
            hypot(light.position.x - point.x, light.position.y - point.y)
        }
        if let photo = photos.first(where: { distance(to: $0.light) <= $0.radius }) {
            return (photo.light, true)
        }
        let light = hit(at: point, in: lights)
        if let photo = hit(at: point, in: photos.map(\.light)),
            light.map({ distance(to: photo) <= distance(to: $0) }) ?? true
        {
            return (photo, true)
        }
        return light.map { ($0, false) }
    }

    struct Place: Hashable, Sendable {
        let city: String?
        let country: String?

        init(_ asset: Asset) {
            city = Self.label(asset.city)
            country = Self.label(asset.country)
        }

        private static func label(_ value: String?) -> String? {
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value
        }
    }

    struct Coverage: Sendable {
        let count: Int
        let countries: [String: Int]
        let city: String?
        let placeCount: Int

        init(count: Int, places: [Place: Int], spotCount: Int) {
            self.count = count
            var countries: [String: Int] = [:]
            for (place, count) in places {
                if let country = place.country { countries[country, default: 0] += count }
            }
            self.countries = countries
            city = places.count == 1 ? places.keys.first?.city : nil
            placeCount = places.keys.contains { $0.city != nil } ? places.count : spotCount
        }

        var worldLine: String { "\(photoCount(count)) · \(countryCount(countries.count))" }
        var tileLine: String { countries.count > 1 ? countryCount(countries.count) : Atlas.placeCount(placeCount) }
    }

    struct Heading: Equatable, Sendable {
        let title: String
        let subtitle: String
        let isCity: Bool
        let newestDay: Date?
    }

    /// Build from the visible light cut when the camera comes to rest. Each group contributes its
    /// real per-country counts, including photos that have coordinates but no name.
    @concurrent static func heading(in library: Library, visible: [Light], at scale: Double) async throws -> Heading {
        var newest: Asset?
        var count = 0
        var places: [Place: Int] = [:]
        for light in visible {
            try Task.checkCancellation()
            let group = library.groups[light.id]
            let photo = library.newest(in: light.id)
            if newest.map({ ByHeart.newestFirst(photo, $0) }) ?? true { newest = photo }
            count += group.count
            if scale >= 2 * AtlasCamera.wholeEarthScale {
                for (place, total) in group.places { places[place, default: 0] += total }
            }
        }
        let day = newest.map { LocalClock.startOfDay($0.localDate) }
        guard scale >= 2 * AtlasCamera.wholeEarthScale else {
            return Heading(title: "atlas", subtitle: library.coverage.worldLine, isCity: false, newestDay: day)
        }
        let coverage = Coverage(count: count, places: places, spotCount: 0)
        let country = coverage.countries.first { $0.value * 100 > 55 * count }?.key
        let mostly =
            scale >= cityScale ? places.first { $0.key.city != nil && $0.value * 100 > 55 * count }?.key.city : nil
        let city = coverage.city ?? mostly
        return Heading(
            title: city ?? country ?? "atlas", subtitle: "\(photoCount(count)) here",
            isCity: city != nil, newestDay: day)
    }

    static func groupName(_ places: [Place: Int]) -> String {
        if places.count == 1, let place = places.keys.first { return place.city ?? place.country ?? "somewhere" }
        let countries = Set(places.keys.compactMap(\.country))
        if countries.count > 1 { return countryCount(countries.count) }
        if countries.count == 1 || places.keys.contains(where: { $0.city != nil }) { return placeCount(places.count) }
        return "somewhere"
    }

    struct AreaPhotos: Sendable {
        struct Year: Sendable, Identifiable {
            let year: Int
            let assets: [Asset]
            var id: Int { year }
            let mosaic: PhotoMosaic
            var cover: Asset? { mosaic.cover }

            init(year: Int, assets: [Asset], cover: Asset) {
                self.year = year
                self.assets = assets
                mosaic = PhotoMosaic(cover: cover, assets: assets)
            }
            var subtitle: String { photoCount(assets.count) }
        }

        let title: String
        private let country: String?
        private let omittingCountry: Bool
        let assets: [Asset]
        let years: [Year]
        var newestDay: Date? { assets.first.map { LocalClock.startOfDay($0.localDate) } }

        init(assets: [Asset], places: [Place: Int], omittingCountry: Bool) {
            self.assets = assets
            title = groupName(places)
            years = Dictionary(grouping: assets) { LocalClock.year($0.localDate) }
                .compactMap { year, photos in photos.first.map { Year(year: year, assets: photos, cover: $0) } }
                .sorted { $0.year > $1.year }
            let countries = Set(places.keys.compactMap(\.country))
            country = countries.count == 1 && countries.first != title ? countries.first : nil
            self.omittingCountry = omittingCountry
        }

        var subtitle: String { subtitle(omittingCountry: omittingCountry) }

        func subtitle(omittingCountry: Bool) -> String {
            var parts: [String] = []
            if !omittingCountry, let country { parts.append(country) }
            parts.append(photoCount(assets.count))
            if let newest = years.first?.year, let oldest = years.last?.year {
                parts.append(newest == oldest ? "\(newest)" : "\(oldest) to \(newest)")
            }
            return parts.joined(separator: " · ")
        }
    }

    static func photoCount(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "photo" : "photos")" }
    static func countryCount(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "country" : "countries")" }
    static func placeCount(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "place" : "places")" }

    /// The existing People timeline supplies the co-occurrences of one selected person for every
    /// entry. Add that anchor back in so With and Only mean the same thing on either page.
    static func matchingIDs(
        _ filter: PersonTimeline.Together, anchoredAt personID: String, entries: [PersonAsset]
    ) throws -> Set<String> {
        var matches: Set<String> = []
        let wanted = Set(filter.ids)
        guard wanted.contains(personID) else { return matches }
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            var people = entry.otherNamedPersonIDs
            people.insert(personID)
            if filter.matches(people, wanted: wanted) { matches.insert(entry.id) }
        }
        return matches
    }

    struct TilePlace: Sendable {
        let point: GeoPoint
        let photo: Asset
    }

    /// Prefer areas at least 100 km from the previous place and outside the last five.
    /// Within each tier, favor areas at least 1,000 km from home and give them equal weight.
    static func nextPlace(
        from places: [TilePlace], recent: [GeoPoint], home: GeoPoint? = nil, using rng: inout some RandomNumberGenerator
    ) throws -> TilePlace? {
        let recentVectors = recent.suffix(5).map(AtlasProjection.vector)
        let homeVector = home.map(AtlasProjection.vector)
        let minimum = chord(forRadians: 100_000 / earthRadius)
        let minimumFromHome = chord(forRadians: 1_000_000 / earthRadius)
        let previous = recentVectors.last
        var choice: TilePlace?, farthest: TilePlace?
        var bestRank = -1, choiceCount = 0
        var farthestDistance = -1.0
        for (index, place) in places.enumerated() {
            if index.isMultiple(of: 1024) { try Task.checkCancellation() }
            let vector = AtlasProjection.vector(at: place.point)
            let distance = previous.map { simd_distance_squared(vector, $0) } ?? .infinity
            if distance > farthestDistance {
                farthest = place
                farthestDistance = distance
            }
            guard distance >= minimum * minimum else { continue }
            let fresh = !recentVectors.contains { simd_distance_squared(vector, $0) <= spotChord * spotChord }
            let farFromHome =
                homeVector.map { simd_distance_squared(vector, $0) >= minimumFromHome * minimumFromHome } ?? false
            let rank = (fresh ? 2 : 0) + (farFromHome ? 1 : 0)
            guard rank >= bestRank else { continue }
            if rank > bestRank {
                bestRank = rank
                choiceCount = 0
            }
            choiceCount += 1
            if Int.random(in: 0..<choiceCount, using: &rng) == 0 { choice = place }
        }
        return choice ?? farthest
    }
}

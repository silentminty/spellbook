import Testing

@testable import SpellBook

nonisolated struct HomeMapRegionTests {
    private func contains(_ region: HomeMapRegion, _ point: GeoPoint) -> Bool {
        var east = abs(point.lon - region.center.lon)
        if east > 180 { east = 360 - east }
        return abs(point.lat - region.center.lat) <= region.latitudeSpan / 2 && east <= region.longitudeSpan / 2
    }

    @Test func noPlacesNoRegion() {
        #expect(HomeMapRegion([]) == nil)
    }

    @Test func onePlaceIsInTheMiddleWithItsSurroundings() throws {
        let point = GeoPoint(lat: 27.95, lon: -82.46)
        let region = try #require(HomeMapRegion([point]))
        #expect(abs(region.center.lat - point.lat) < 0.0001)
        #expect(abs(region.center.lon - point.lon) < 0.0001)
        #expect(region.latitudeSpan == HomeMapRegion.minimumSpan)
        #expect(region.longitudeSpan == HomeMapRegion.minimumSpan)
    }

    @Test func closePlacesKeepTheSmallestSpan() throws {
        let points = [GeoPoint(lat: 27.95, lon: -82.46), GeoPoint(lat: 27.96, lon: -82.44)]
        let region = try #require(HomeMapRegion(points))
        #expect(region.latitudeSpan == HomeMapRegion.minimumSpan)
        #expect(points.allSatisfy { contains(region, $0) })
    }

    @Test func farApartPlacesAllShowWithRoomAround() throws {
        let points = [
            GeoPoint(lat: 27.95, lon: -82.46), GeoPoint(lat: 51.5, lon: -0.1), GeoPoint(lat: 35.7, lon: 139.7),
        ]
        let region = try #require(HomeMapRegion(points))
        #expect(points.allSatisfy { contains(region, $0) })
        #expect(region.longitudeSpan <= 360)
        #expect(region.latitudeSpan > 51.5 - 27.95)
    }

    @Test func placesOnBothSidesOfTheDateLineStayTogether() throws {
        let points = [GeoPoint(lat: -17.7, lon: 178), GeoPoint(lat: -14.3, lon: -170)]
        let region = try #require(HomeMapRegion(points))
        #expect(points.allSatisfy { contains(region, $0) })
        #expect(abs(region.longitudeSpan - 12 * HomeMapRegion.room) < 0.0001)
        #expect(abs(region.center.lon - -176) < 0.0001)
    }

    @Test func aSpanNeverReachesPastAPole() throws {
        let region = try #require(HomeMapRegion([GeoPoint(lat: 89.9, lon: 0), GeoPoint(lat: 89.8, lon: 1)]))
        #expect(region.center.lat + region.latitudeSpan / 2 <= 90)
    }
}

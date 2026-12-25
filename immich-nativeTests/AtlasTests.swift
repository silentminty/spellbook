import CoreGraphics
import Foundation
import Testing
@testable import immich_native

private let viewport = CGRect(x: -195, y: -400, width: 390, height: 800)

nonisolated private func photo(
    _ id: String, lat: Double? = 45, lon: Double? = 9, city: String? = "Milan", country: String? = "Italy",
    day: Int = 20250101, offset: Double = 0, favorite: Bool = false, trashed: Bool = false, video: Bool = false
) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.dateFromDayKey(day), localOffsetHours: offset,
        isImage: !video, ratio: 1, isFavorite: favorite, isTrashed: trashed,
        city: city, country: country, latitude: lat, longitude: lon)
}

struct AtlasProjectionTests {
    @Test func theSamePointRoundTripsOnTheGlobeInTheBlendAndOnTheMap() throws {
        for scale in [174.0, 1_500, 2_000, 2_750, 3_500, 4_000, 4_000_000] {
            let camera = AtlasCamera(center: GeoPoint(lat: 46, lon: 179.9999), scale: scale)
            let point = GeoPoint(lat: 46.0001, lon: -179.9999)
            let projected = camera.projection.project(point)
            #expect(projected.isVisible && projected.offset.x > 0 && projected.offset.y < 0)
            let recovered = try #require(camera.projection.coordinate(at: projected.offset))
            #expect(recovered.distanceKm(to: point) < 0.0001)
        }
    }

    @Test func projectionStaysContinuousAndHidesTheFarSideOfTheGlobe() throws {
        let center = GeoPoint(lat: 24, lon: 170)
        let point = GeoPoint(lat: 26, lon: -175)
        for threshold in [AtlasCamera.globeEnd, AtlasCamera.mapStart] {
            let before = AtlasCamera(center: center, scale: threshold - 0.001).projection.project(point)
            let after = AtlasCamera(center: center, scale: threshold + 0.001).projection.project(point)
            #expect(hypot(before.offset.x - after.offset.x, before.offset.y - after.offset.y) < 0.01)
        }
        let globe = AtlasCamera(center: center).projection
        #expect(!globe.project(GeoPoint(lat: -24, lon: -10)).isVisible)
        #expect(globe.coordinate(at: CGPoint(x: 180, y: 0)) == nil)
        let pole = GeoPoint(lat: 90, lon: 170)
        let overPole = AtlasCamera(center: GeoPoint(lat: 84, lon: 170)).projection
        let recovered = try #require(overPole.coordinate(at: overPole.project(pole).offset))
        #expect(abs(recovered.lat - 90) < 1e-7)
        let map = AtlasCamera(center: center, scale: 4_000).projection
        #expect(abs(map.worldWidth - 2 * Double.pi * 4_000 * cos(24 * Double.pi / 180)) < 1e-7)
    }

    @Test func dragCrossesTheDateLineAndZoomFollowsTheFingers() throws {
        let from = CGPoint(x: 0, y: 0)
        let to = CGPoint(x: -60, y: -30)
        let camera = AtlasCamera(center: GeoPoint(lat: 15, lon: 179), scale: 500)
        let dragged = camera.dragged(from: from, to: to)
        #expect(dragged.center.lon < -170)
        let afterDrag = dragged.projection.project(camera.center).offset
        #expect(hypot(afterDrag.x - to.x, afterDrag.y - to.y) < 0.001)

        let start = CGPoint(x: 85, y: -70)
        let end = CGPoint(x: 52, y: -30)
        let anchor = try #require(camera.projection.coordinate(at: start))
        let zoomed = camera.zoomed(by: 5.5, from: start, to: end)
        let afterZoom = zoomed.projection.project(anchor).offset
        #expect(hypot(afterZoom.x - end.x, afterZoom.y - end.y) < 0.001)
        #expect(camera.zoomed(by: 0.001, from: from, to: from).scale == AtlasCamera.wholeEarthScale)
        #expect(camera.zoomed(by: 1e8, from: from, to: from).scale == AtlasCamera.streetScale)
        let polar = AtlasCamera(center: GeoPoint(lat: 89, lon: 540))
        #expect(polar.center.lat == AtlasCamera.maximumLatitude && polar.center.lon == -180)
    }
}

struct AtlasRulesTests {
    @Test func theSavedIdIsStableAndAvailabilityCountsLocatedVideosToo() throws {
        let invalid = [
            photo("removed"), photo("trashed", trashed: true), photo("missing", lat: nil),
            photo("sentinel", lat: 0, lon: 0), photo("invalid", lat: 95), photo("nan", lon: .nan),
        ]
        let library = try Atlas.Library(assets: invalid, removed: ["removed"])
        #expect(library.count == 0 && !library.isAvailable)
        let one = try Atlas.Library(assets: invalid + [photo("video", video: true)], removed: ["removed"])
        #expect(one.count == 1 && one.isAvailable)
        #expect(
            Spells.availability(.passport, assets: Array(invalid.dropFirst()), namedPeopleCount: 0, today: Date())
                .reason
                == "Needs a photo with a location")
        #expect(Spells.availability(.passport, assets: one.assets, namedPeopleCount: 0, today: Date()).isAvailable)
        #expect(SpellID(rawValue: "passport") == .passport && SpellID.passport.title == "Atlas")
        #expect(SpellLore.emblem(.passport) == "globe.americas.fill")
    }

    @Test func streetSpotsUseMetersAcrossTheDateLineAndAtThePoles() throws {
        let library = try Atlas.Library(assets: [
            photo("a", lat: 0, lon: 179.99995), photo("b", lat: 0, lon: -179.99985),
            photo("c", lat: 0, lon: -179.99980), photo("north-a", lat: 90, lon: 42),
            photo("north-b", lat: 90, lon: -95),
        ])
        let scale = AtlasCamera.streetScale
        #expect(library.group(containing: "a", at: scale) == library.group(containing: "b", at: scale))
        #expect(library.group(containing: "a", at: scale) != library.group(containing: "c", at: scale))
        #expect(library.group(containing: "north-a", at: scale) == library.group(containing: "north-b", at: scale))
        let camera = AtlasCamera(center: GeoPoint(lat: 0, lon: 179.99995), scale: scale)
        #expect(library.visible(camera: camera, in: viewport).map(\.count).sorted() == [1, 2])
    }

    @Test func twoSpotsInOneCitySplitAndGatherWithTheSameParent() throws {
        let camera = AtlasCamera(center: GeoPoint(lat: 45, lon: 9))
        let library = try Atlas.Library(
            assets: [
                photo("old-heart", day: 20240101, favorite: true),
                photo("new-heart", day: 20250101, favorite: false),
                photo("newest", day: 20260101),
                photo("other", lon: 9.001, day: 20260102, favorite: true),
            ], favorites: ["old-heart": false, "new-heart": true])
        let first = library.visible(camera: camera, in: viewport)
        #expect(first.count == 1)
        let parent = try #require(first.first)
        #expect(parent.count == 4)
        #expect(library.representative(in: parent.id).id == "new-heart")
        #expect(library.newest(in: parent.id).id == "other")
        let close = AtlasCamera(center: camera.center, scale: AtlasCamera.streetScale)
        let split = library.visible(camera: close, in: viewport)
        #expect(split.map(\.count).sorted() == [1, 3])
        #expect(split.allSatisfy { library.parent(of: $0.id) == parent.id })
        #expect(library.visible(camera: camera, in: viewport).map(\.id) == first.map(\.id))
    }

    @Test func cullingKeepsEveryVisibleGroupNearTheDateLineAndPoles() throws {
        let photos = (0..<200).map { i in
            photo("p\(i)", lat: 82 + Double(i % 20) * 0.4, lon: i.isMultiple(of: 2) ? 179.91 : -179.91)
        }
        let library = try Atlas.Library(assets: photos)
        for scale in [174.0, 1_500, 2_750, 3_900, 4_000, 60_000] {
            let camera = AtlasCamera(center: GeoPoint(lat: 84, lon: -179.99), scale: scale)
            let ids = Set(photos.compactMap { library.group(containing: $0.id, at: scale) })
            let expected = ids.filter {
                let projection = camera.projection.project(library.groups[$0].point)
                return projection.isVisible && viewport.contains(projection.offset)
            }
            #expect(Set(library.visible(camera: camera, in: viewport).map(\.id)) == expected)
        }
    }

    @Test func roundPhotosDoNotOverlapAndTheNearestLightWithin22PointsWins() throws {
        let library = try Atlas.Library(assets: (1...23).map { photo("p\($0)", lat: 40 + Double($0) * 0.3) })
        let whole = AtlasCamera(center: GeoPoint(lat: 44, lon: 9))
        #expect(Atlas.roundPhotoOpacity(at: whole.scale) == 0)
        #expect(Atlas.roundPhotoOpacity(at: 1.3 * whole.scale) < 1e-10)
        #expect(abs(Atlas.roundPhotoOpacity(at: 1.55 * whole.scale) - 0.5) < 1e-10)
        #expect(Atlas.roundPhotoOpacity(at: 1.8 * whole.scale) > 1 - 1e-10)
        #expect(!Atlas.roundPhotos(in: library, camera: whole, viewport: viewport).isEmpty)
        #expect(Atlas.roundPhotos(in: library, camera: whole, viewport: viewport).count <= 4)
        let camera = AtlasCamera(center: whole.center, scale: 5_000)
        let photos = Atlas.roundPhotos(in: library, camera: camera, viewport: viewport)
        #expect(photos.count > 4 && photos.count <= 22)
        #expect(photos.map(\.place) == ["Milan"] + Array(repeating: nil, count: photos.count - 1))  // named once
        for (i, a) in photos.enumerated() {
            for b in photos.dropFirst(i + 1) {
                #expect(
                    hypot(a.light.position.x - b.light.position.x, a.light.position.y - b.light.position.y)
                        >= (a.diameter + b.diameter) / 2)
            }
        }

        let a = Atlas.Light(id: 1, position: .zero, opacity: 1, count: 3)
        let b = Atlas.Light(id: 2, position: CGPoint(x: 10, y: 0), opacity: 1, count: 8)
        #expect(Atlas.hit(at: CGPoint(x: 8, y: 0), in: [a, b])?.id == 2)
        #expect(Atlas.hit(at: CGPoint(x: 32, y: 0), in: [a, b])?.id == 2)
        #expect(Atlas.hit(at: CGPoint(x: 33, y: 0), in: [a, b]) == nil)
        #expect(a.diameter(at: AtlasCamera.streetScale) > a.diameter(at: AtlasCamera.wholeEarthScale))
    }

    @Test func aRoundPhotoSitsOnItsOwnPlaceAndIsNamedAfterIt() throws {
        let doha = GeoPoint(lat: 25.28, lon: 51.53)
        let single = photo(
            "masdar", lat: 24.43, lon: 54.61, city: "Masdar City", country: "United Arab Emirates", day: 20250103)
        let pair = ["a", "b"].map { photo($0, lat: doha.lat, lon: doha.lon, city: "Doha", country: "Qatar") }
        for assets in [[single] + pair, pair + [single]] {
            let library = try Atlas.Library(assets: assets)
            let far = AtlasCamera(center: GeoPoint(lat: 25, lon: 53), scale: 700)
            let merged = Atlas.roundPhotos(in: library, camera: far, viewport: viewport)
            #expect(merged.map(\.place) == ["Doha"] && merged.map(\.badge) == ["3"])
            let position = try #require(merged.first).light.position
            let expected = far.projection.project(doha).offset
            #expect(hypot(position.x - expected.x, position.y - expected.y) < 0.001)
            #expect(library.visible(camera: far, in: viewport).count == 2)

            let near = AtlasCamera(center: far.center, scale: 2_000)
            let split = Atlas.roundPhotos(in: library, camera: near, viewport: viewport)
            #expect(split.map(\.place) == ["Doha", "Masdar City"] && split.map(\.badge) == ["2", nil])
            #expect(
                Atlas.roundPhotos(in: library, camera: far, viewport: viewport, insideOneCity: true).map(\.place) == [
                    nil
                ])
        }
    }

    @Test func roundPhotoRimsTakePriorityAndUncoveredLightsUseScreenPoints() throws {
        let page = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 1024, height: 1024), isPad: true)
        let scale = AtlasCamera.wholeEarthScale
        let point = page.point(CGPoint(x: 15, y: 0), at: scale)
        let light = Atlas.Light(id: 1, position: page.origin, opacity: 1, count: 1)
        #expect(Atlas.hit(at: point, lights: [light], photos: []) == nil)

        let marker = Atlas.PhotoHit(light: Atlas.Light(id: 2, position: page.origin, opacity: 1, count: 12), radius: 30)
        let competing = Atlas.Light(id: 3, position: point, opacity: 1, count: 1)
        let hit = try #require(Atlas.hit(at: point, lights: [competing], photos: [marker]))
        #expect(hit.light.id == 2 && hit.isPhoto)
    }

    @Test func anOpenAreaFollowsRebuildsAndFiltersAtItsOriginalScale() async throws {
        let a = photo("a")
        let b = photo("b", lon: 9.0001, day: 20260101)
        let outside = photo("outside", lon: 12, day: 20260102)
        let first = try Atlas.Library(assets: [a, b, outside], matching: [a.id])
        let group = try #require(first.group(containing: a.id, at: AtlasCamera.streetScale))
        let area = try await first.openArea(for: group, anchorID: a.id, level: 0)
        let new = photo("new", day: 20260103)
        let full = try Atlas.Library(assets: [outside, b, a, new], favorites: [b.id: true])
        #expect(
            first.group(containing: a.id, at: AtlasCamera.streetScale)
                != full.group(containing: a.id, at: AtlasCamera.streetScale))
        let shown = try Atlas.Library(assets: full.assets, matching: [b.id, outside.id, new.id])
        let photos = try #require(try await shown.photos(in: area, includingMatchesFrom: full))
        #expect(photos.assets.map(\.id) == [new.id, b.id])
        #expect(photos.assets.last?.isFavorite == true)
        #expect(photos.newestDay == LocalClock.dateFromDayKey(20260103))

        let distant = try Atlas.Library(assets: [outside])
        #expect(try await distant.photos(in: area, includingMatchesFrom: full) == nil)
        let trimmed = try Atlas.Library(assets: [a, b, outside], removed: [a.id])
        let original = Atlas.Library.OpenArea(assetIDs: [a.id, b.id], anchorID: a.id, level: 0)
        #expect(try await trimmed.photos(in: original, includingMatchesFrom: trimmed)?.assets.map(\.id) == [b.id])
    }

    @Test func missingPlaceNamesAndYearBoundariesUseTheAtlasRules() async throws {
        let library = try Atlas.Library(assets: [
            photo("country", city: nil), photo("unknown", lon: 9.001, city: nil, country: nil),
            photo("city-new", lon: 9.002), photo("city-old", lon: 9.002, day: 20240101, offset: -2),
        ])
        let scale = AtlasCamera.streetScale
        let country = try #require(library.group(containing: "country", at: scale))
        let unknown = try #require(library.group(containing: "unknown", at: scale))
        let city = try #require(library.group(containing: "city-new", at: scale))
        let countryArea = try await library.openArea(for: country, anchorID: "country", level: 0)
        let unknownArea = try await library.openArea(for: unknown, anchorID: "unknown", level: 0)
        let cityArea = try await library.openArea(for: city, anchorID: "city-new", level: 0)
        #expect(try await library.photos(in: countryArea)?.title == "Italy")
        #expect(try await library.photos(in: unknownArea)?.title == "somewhere")
        let photos = try #require(try await library.photos(in: cityArea))
        #expect(photos.title == "Milan")
        #expect(photos.subtitle == "Italy · 2 photos · 2023 to 2025")
        #expect(photos.years.map(\.year) == [2025, 2023])
        #expect(photos.years.map { $0.cover?.id } == ["city-new", "city-old"])
        #expect(try await library.photos(in: cityArea, omittingCountry: true)?.subtitle == "2 photos · 2023 to 2025")
    }

    @Test func theTitleUsesAVisibleCityOrACountryWithMoreThan55Percent() async throws {
        let photos =
            (0..<12).map { photo("it\($0)", city: nil) }
            + (0..<9).map { photo("fr\($0)", lon: 9.1, city: nil, country: "France") }
        let center = GeoPoint(lat: 45, lon: 9)
        let camera = AtlasCamera(center: center, scale: 1_000)
        for (drop, expected) in [(0, "Italy"), (1, "atlas")] {
            let library = try Atlas.Library(assets: Array(photos.dropFirst(drop)))
            let lights = library.visible(camera: camera, in: viewport)
            let heading = try await Atlas.heading(in: library, visible: lights, at: camera.scale)
            #expect(heading.title == expected)
            #expect(heading.subtitle == "\(photos.count - drop) photos here")
            #expect(!heading.isCity && heading.newestDay == LocalClock.dateFromDayKey(20250101))
        }
        let library = try Atlas.Library(assets: [photo("city")])
        let lights = library.visible(camera: camera, in: viewport)
        #expect(try await Atlas.heading(in: library, visible: lights, at: camera.scale).title == "Milan")
        #expect(
            try await Atlas.heading(in: library, visible: lights, at: AtlasCamera.wholeEarthScale).subtitle
                == "1 photo · 1 country")
    }

    @Test func theCityMostPhotosAreFromIsTheTitleOnceCloseEnough() async throws {
        let photos = (1...6).map { photo("m\($0)") } + [photo("stray", lon: 9.21, city: "Sesto")]
        let library = try Atlas.Library(assets: photos)
        for (scale, title) in [(Atlas.cityScale, "Milan"), (Atlas.cityScale / 2, "Italy")] {
            let camera = AtlasCamera(center: GeoPoint(lat: 45, lon: 9.1), scale: scale)
            let heading = try await Atlas.heading(
                in: library, visible: library.visible(camera: camera, in: viewport), at: scale)
            #expect(
                heading.title == title && heading.isCity == (title == "Milan") && heading.subtitle == "7 photos here")
        }
    }

    @Test func withAllowsOtherPeopleAndOnlyCanLeaveNoLights() throws {
        let photos = [photo("a"), photo("ab"), photo("abc")]
        let entries = [
            PersonAsset(asset: photos[0]), PersonAsset(asset: photos[1], otherNamedPersonIDs: ["b"]),
            PersonAsset(asset: photos[2], otherNamedPersonIDs: ["b", "c"]),
        ]
        let with = try Atlas.matchingIDs(.init(ids: ["a", "b"]), anchoredAt: "a", entries: entries)
        let only = try Atlas.matchingIDs(.init(ids: ["a", "b"], only: true), anchoredAt: "a", entries: entries)
        let empty = try Atlas.matchingIDs(.init(ids: ["a", "d"], only: true), anchoredAt: "a", entries: entries)
        #expect(with == ["ab", "abc"] && only == ["ab"] && empty.isEmpty)
        let library = try Atlas.Library(assets: photos, matching: empty)
        #expect(library.assets.isEmpty && library.visible(camera: AtlasCamera(), in: viewport).isEmpty)
    }

    @Test func theTilePrefersAnUnseenAreaFarFromTheLastPlace() throws {
        let points = [9.0, 9.01, 11.0, 13.0]
        let places = points.enumerated().map { index, lon in
            Atlas.TilePlace(point: GeoPoint(lat: 45, lon: lon), photo: photo("p\(index)", lon: lon))
        }
        var rng = SeededGenerator(seed: 42)
        let next = try Atlas.nextPlace(from: places, recent: [places[2].point, places[0].point], using: &rng)
        #expect(next?.photo.id == "p3")
        let nearby = Array(places.prefix(2))
        #expect(try Atlas.nextPlace(from: nearby, recent: [places[0].point], using: &rng)?.photo.id == "p1")
    }

    @Test func theTilePrefersDistantPlacesWithinTheExistingHistoryRules() throws {
        let home = GeoPoint(lat: 0, lon: 0)
        let areas = [2.0, 3, 18, 40].map { lon in
            Atlas.TilePlace(
                point: GeoPoint(lat: home.lat, lon: lon), photo: photo(String(lon), lat: home.lat, lon: lon))
        }
        for seed in 0..<20 {
            var rng = SeededGenerator(seed: UInt64(seed))
            let next = try Atlas.nextPlace(from: areas, recent: [], home: home, using: &rng)
            #expect(next?.point.distanceKm(to: home) ?? 0 >= 1_000)
            let nearby = try Atlas.nextPlace(
                from: Array(areas.prefix(2)), recent: [areas[0].point], home: home, using: &rng)
            #expect(nearby?.photo.id == areas[1].photo.id)
            let history = Array(areas.suffix(2)).map(\.point)
            let fresh = try Atlas.nextPlace(from: areas, recent: history, home: home, using: &rng)
            #expect(areas.prefix(2).contains { $0.photo.id == fresh?.photo.id })
        }
    }

    @Test func aCancelledBuildStops() async {
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(throws: CancellationError.self) { try Atlas.Library(assets: [photo("a")]) }
        }
        await task.value
    }
}

@MainActor struct AtlasStoreTests {
    @Test func thePageFilterAndEditsFollowTheLibraryWhileTheTileKeepsItsOwnCounts() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 4)
        let photos = (0..<6).map { photo("p\($0)", lon: Double(9 + $0 * 5)) }
        #expect(store.spellAvailability == nil && store.turnTile() == nil)
        await store.updateLibrary(photos).value
        #expect(store.spellAvailability?.isAvailable == true)
        await store.setFilter(.init(ids: ["a"]), anchoredAt: "a", entries: [PersonAsset(asset: photos[0])])?.value
        #expect(store.pageLibrary?.count == 1 && store.library?.count == 6 && !store.isFiltering)
        await store.turnTile()?.value
        #expect(store.tilePlace != nil && store.tileOpening == nil)
        #expect(store.tileTurnRevision == 1 && store.turnTile() == nil)
        await store.updateLibrary(photos, removed: [photos[0].id]).value
        #expect(store.pageLibrary?.count == 0 && store.library?.count == 5)
        store.clearFilter()
        #expect(store.pageLibrary?.count == 5 && store.filter.isEmpty)
        store.enteredBackground()
        #expect(store.tileOpening == .newPlace)
        await store.updateLibrary([photos[0]]).value
        await store.turnTile()?.value
        store.enteredBackground()
        #expect(store.tilePlace?.photo.id == photos[0].id && store.tileOpening == nil)
        #expect(store.tileTurnRevision == 1)
        store.stop()
    }

    @Test func homeAndTileChoiceUseTheWholeLibraryEvenWhilePhotosAreFiltered() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 4)
        let near = photo("near", lat: 20, lon: 10)
        let far = photo("far", lat: 22, lon: 45)
        await store.updateLibrary([near, far]).value
        let fallback = try #require(store.library?.openingCenter)
        #expect(store.homeCenter?.distanceKm(to: fallback) ?? 1 < 0.001)
        let home = GeoPoint(lat: 20, lon: 9)
        store.home = home
        #expect(store.homeCenter?.distanceKm(to: home) ?? 1 < 0.001)
        #expect(store.tilePoint?.distanceKm(to: home) ?? 1 < 0.001)

        await store.setFilter(.init(ids: ["a"]), anchoredAt: "a", entries: [PersonAsset(asset: near)])?.value
        await store.turnTile()?.value
        #expect(store.tilePlace?.photo.id == far.id)
        #expect(store.homeCenter?.distanceKm(to: home) ?? 1 < 0.001)
        store.enteredBackground()
        #expect(store.tilePoint?.distanceKm(to: home) ?? 1 < 0.001)
        #expect(store.displayedTilePlace == nil)

        // The next launch stands at home before its library has loaded; another server knows nothing yet.
        let relaunched = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 5)
        #expect(relaunched.tilePoint == home && relaunched.homeCenter == home)
        let other = AtlasStore(server: URL(string: "https://other.example.test")!, defaults: defaults, seed: 5)
        #expect(other.tilePoint == nil && other.homeCenter == nil)
        relaunched.home = nil
        #expect(AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 6).home == nil)
    }

    @Test func openPhotosKeepTheTappedMembershipThenFollowFilteredLibraryEdits() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 4)
        let anchor = photo("anchor")
        let neighbor = photo("neighbor", lon: 9.00001)
        let outside = photo("outside", lon: 30)
        await store.updateLibrary([anchor, outside]).value
        await store.setFilter(
            .init(ids: ["a"]), anchoredAt: "a",
            entries: [anchor, neighbor, outside].map { PersonAsset(asset: $0) })?.value
        let revision = store.pageRevision
        let shown = try #require(store.pageLibrary)
        let group = try #require(shown.group(containing: anchor.id, at: AtlasCamera.streetScale))
        let area = try await shown.openArea(for: group, anchorID: anchor.id, level: 0)
        #expect(
            try await store.photos(in: area, openedAt: revision, omittingCountry: false)?.assets.map(\.id) == [
                anchor.id
            ])

        await store.updateLibrary([anchor, neighbor, outside]).value
        let updated = try #require(try await store.photos(in: area, openedAt: revision, omittingCountry: false))
        #expect(Set(updated.assets.map(\.id)) == [anchor.id, neighbor.id])

        await store.updateLibrary([anchor, neighbor, outside], removed: [anchor.id, neighbor.id]).value
        #expect(try await store.photos(in: area, openedAt: revision, omittingCountry: false) == nil)
        #expect(store.appliedFilter.ids == ["a"] && store.pageLibrary?.count == 1)
    }

    @Test func cancellingAnOffscreenTileLeavesItsTurnOwedAcrossLibraryUpdates() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 4)
        let photos = [photo("a"), photo("b", lon: 35)]
        await store.updateLibrary(photos).value
        let revision = store.libraryRevision
        let pending = try #require(store.turnTile())
        store.cancelTileTurn()
        await pending.value
        #expect(store.tileOpening == .firstPlace && store.tilePlace == nil && store.tileTurnRevision == 0)
        await store.updateLibrary(photos + [photo("c", lon: -35)]).value
        #expect(store.libraryRevision != revision)
        await store.turnTile()?.value
        #expect(store.tileOpening == nil && store.tilePlace != nil && store.tileTurnRevision == 1)
    }

    @Test func replacingAPendingFilterKeepsTheLastPublishedLights() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AtlasStore(server: URL(string: "https://example.test")!, defaults: defaults, seed: 4)
        let a = photo("a")
        let b = photo("b")
        await store.updateLibrary([a, b]).value
        await store.setFilter(.init(ids: [a.id]), anchoredAt: a.id, entries: [PersonAsset(asset: a)])?.value
        let revision = store.pageRevision
        let pending = store.setFilter(.init(ids: [b.id]), anchoredAt: b.id, entries: [PersonAsset(asset: b)])
        store.cancelFilterChange()
        await pending?.value
        #expect(store.pageRevision == revision)
        #expect(store.appliedFilter.ids == [a.id])
        #expect(store.pageLibrary?.assets.map(\.id) == [a.id])
        #expect(!store.isFiltering)
    }

    @Test func aNewStoreRemembersItsOwnServerTileHistory() async throws {
        let (defaults, suite) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let photos = (0..<5).map { photo("p\($0)", lon: $0.isMultiple(of: 2) ? 9 : 12) }
        let server = URL(string: "https://example.test")!
        let first = AtlasStore(server: server, defaults: defaults, seed: 4)
        await first.updateLibrary(photos).value
        await first.turnTile()?.value
        let same = AtlasStore(server: server, defaults: defaults, seed: 4)
        let other = AtlasStore(server: URL(string: "https://other.example.test")!, defaults: defaults, seed: 4)
        await same.updateLibrary(photos).value
        await other.updateLibrary(photos).value
        await same.turnTile()?.value
        await other.turnTile()?.value
        #expect(first.tilePlace?.point != same.tilePlace?.point)
        #expect(first.tilePlace?.point == other.tilePlace?.point)
    }

    private func testDefaults() throws -> (UserDefaults, String) {
        let suite = "AtlasStoreTests.\(UUID())"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }
}

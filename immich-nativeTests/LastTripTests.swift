import CoreGraphics
import Foundation
import Testing
@testable import immich_native

private let today = LocalClock.date(year: 2026, month: 12, day: 22)
private let home = GeoPoint(lat: 38.72, lon: -9.14)

private func photo(_ id: String, _ time: String, _ lat: Double? = nil, _ lon: Double? = nil, city: String? = nil, country: String? = nil,
                   favorite: Bool = false, image: Bool = true, trashed: Bool = false) -> Asset {
    Asset(id: id, fileCreatedAt: ImmichCoding.parseDate("\(time):00Z")!, localOffsetHours: 0, isImage: image, ratio: 1,
          isFavorite: favorite, isTrashed: trashed, city: city, country: country, latitude: lat, longitude: lon)
}

private func trip(_ start: Int, _ end: Int, photos: Int = 20, at center: GeoPoint = GeoPoint(lat: 41.16, lon: -8.63), name: String = "Porto") -> Trip {
    Trip(startDay: start, endDay: end, name: name, country: "Portugal", assetIDs: (0..<photos).map { "\(start)-\($0)" }, center: center, distanceKm: 300)
}

struct LastTripPickTests {
    @Test func aRecentOvernightTripBeatsANewerDayOut() {
        let trips = LastTrip.browsable([trip(20260810, 20260812), trip(20261101, 20261101)], assets: [])
        #expect(trips.map(\.startDay) == [20261101, 20260810])
        #expect(LastTrip.pick(trips, today: today)?.startDay == 20260810)
    }

    @Test func aRecentDayOutBeatsAnOldOvernightTrip() {
        let trips = LastTrip.browsable([trip(20240810, 20240820), trip(20261101, 20261101)], assets: [])
        #expect(LastTrip.pick(trips, today: today)?.startDay == 20261101)
    }

    @Test func withNothingRecentTheNewestOlderTripShows() {
        let trips = LastTrip.browsable([trip(20210810, 20210820), trip(20230810, 20230812)], assets: [])
        #expect(LastTrip.pick(trips, today: today)?.startDay == 20230810)
        #expect(LastTrip.pick([], today: today) == nil)
    }

    @Test func aDayOutNeedsTenPhotosCountingThoseWithoutALocation() {
        let short = trip(20261101, 20261101, photos: 7)
        #expect(LastTrip.browsable([short], assets: []).isEmpty)
        let unlocated = (0..<3).map { photo("u\($0)", "2026-11-01T1\($0):00") }
        #expect(LastTrip.browsable([short], assets: unlocated).count == 1)
        #expect(LastTrip.browsable([short], assets: Array(unlocated.dropLast()) + [photo("x", "2026-11-01T15:00", trashed: true)]).isEmpty)
        #expect(LastTrip.browsable([trip(20261101, 20261102, photos: 2)], assets: []).count == 1)   // a night away always counts
    }

    @Test func aMoveIsNotATrip() {
        #expect(LastTrip.browsable([trip(20260101, 20260301)], assets: []).count == 1)   // 60 days
        #expect(LastTrip.browsable([trip(20260101, 20260302)], assets: []).isEmpty)
    }

    @Test func somewhereVisitedMoreThanSixTimesAYearIsNotATrip() {
        let visits = (1...7).map { trip(20260000 + $0 * 100 + 3, 20260000 + $0 * 100 + 5) }
        #expect(LastTrip.browsable(visits, assets: []).isEmpty)
        #expect(LastTrip.browsable(Array(visits.dropLast()), assets: []).count == 6)
        let elsewhere = trip(20260810, 20260814, at: GeoPoint(lat: 48.86, lon: 2.35), name: "Paris")
        #expect(LastTrip.browsable(visits + [elsewhere], assets: []).map(\.name) == ["Paris"])
    }
}

struct TripStoryTests {
    private let library = [
        photo("before", "2026-09-12T07:00"),
        photo("a", "2026-09-12T09:00", 38.11, 13.36, city: "Palermo", country: "Italy"),
        photo("nogps", "2026-09-12T10:00"),
        photo("b", "2026-09-14T09:00", 37.85, 15.29, city: "Taormina", country: "Italy", favorite: true),
        photo("c", "2026-09-14T12:00", 37.85, 15.28, city: "Taormina", country: "Italy"),
        photo("home", "2026-09-14T13:00", home.lat, home.lon, city: "Lisbon", country: "Portugal"),
        photo("bin", "2026-09-14T14:00", 37.85, 15.28, city: "Taormina", country: "Italy", trashed: true),
        photo("d", "2026-09-15T12:00", 37.07, 15.29, city: "Siracusa", country: "Italy"),
        photo("after", "2026-09-15T20:00"),
    ]
    private let sicily = Trip(startDay: 20260912, endDay: 20260915, name: "Taormina", country: "Italy", assetIDs: ["a", "b", "c", "bin", "d"],
                              center: GeoPoint(lat: 37.7, lon: 14.8), distanceKm: 2000)

    @Test func holdsEverythingBetweenTheFirstAndLastPhotoAway() throws {
        let story = try #require(TripStory.build(sicily, assets: library.shuffled(), today: today))
        #expect(story.assets.map(\.id) == ["a", "nogps", "b", "c", "d"])
        #expect(story.photoCount == 5 && story.route.count == 4)
        #expect(story.days.map(\.number) == [1, 3, 4])   // no photos on day 2
        #expect(story.days.map(\.place) == ["Palermo", "Taormina", "Siracusa"])
        #expect(story.days[1].cover.id == "b")           // the favorite
        #expect(story.ongoingDay == nil)
    }

    @Test func isNamedAfterTheCityOnlyWhenMostOfItWasThere() throws {
        #expect(try #require(TripStory.build(sicily, assets: library, today: today)).name == "Italy")
        let taormina = library.filter { ["b", "c"].contains($0.id) }
        #expect(try #require(TripStory.build(sicily, assets: taormina, today: today)).name == "Taormina")
    }

    @Test func aTripWithoutPhotosLeftHasNoStory() {
        #expect(TripStory.build(sicily, assets: [], today: today) == nil)
    }

    @Test func theLineSaysHowLongWhichDayOrHowLongAgo() throws {
        let story = try #require(TripStory.build(sicily, assets: library, today: today))
        #expect(SpellSubtitle.tripLine(story, today: today) == "Italy · 4 days")
        #expect(SpellSubtitle.tripLine(story, today: LocalClock.date(year: 2027, month: 9, day: 16)) == "Italy · 1 year ago")
        #expect(SpellSubtitle.tripLine(story, today: LocalClock.date(year: 2029, month: 12, day: 1)) == "Italy · 3 years ago")

        let away = library.filter { $0.id != "after" }
        let now = try #require(TripStory.build(sicily, assets: away, today: LocalClock.date(year: 2026, month: 9, day: 16)))
        #expect(SpellSubtitle.tripLine(now, today: LocalClock.date(year: 2026, month: 9, day: 16)) == "Italy · day 5")
        #expect(try #require(TripStory.build(sicily, assets: away, today: LocalClock.date(year: 2026, month: 9, day: 17))).ongoingDay == nil)
    }

    @Test func coverFallsBackToTheBusiestHourAndSkipsVideos() {
        let day = [photo("v", "2026-09-12T08:00", image: false), photo("a", "2026-09-12T09:00"),
                   photo("b", "2026-09-12T12:00"), photo("c", "2026-09-12T12:20"), photo("d", "2026-09-12T12:40")]
        #expect(TripStory.cover(of: day)?.id == "c")
        #expect(TripStory.cover(of: [day[0]])?.id == "v")
        #expect(TripStory.cover(of: []) == nil)
    }
}

struct TripBoardTests {
    private let stops = [GeoPoint(lat: 38.11, lon: 13.36), GeoPoint(lat: 37.85, lon: 15.29), GeoPoint(lat: 37.07, lon: 15.29)]

    @Test func northIsUpAndEverythingFits() {
        let board = TripBoard(points: stops, route: stops)
        #expect(board.pins[0].y < board.pins[2].y && board.pins[0].x < board.pins[1].x)
        let bounds = CGRect(origin: .zero, size: TripBoard.size)
        #expect((board.pins + board.route).allSatisfy(bounds.contains))
        #expect(board.widthKm > 170 && board.widthKm < 450)
    }

    @Test func aTripToOneSpotStillShowsSomeGroundAndSpreadsItsDays() {
        let spot = GeoPoint(lat: 41.16, lon: -8.63)
        let board = TripBoard(points: Array(repeating: spot, count: 4), route: Array(repeating: spot, count: 9))
        #expect(abs(board.widthKm - TripBoard.minimumWidthKm) < 0.01)
        #expect(board.route == board.pins)   // within a city the line goes from day to day
        for i in board.pins.indices { for j in board.pins.indices where j > i {
            #expect(hypot(board.pins[i].x - board.pins[j].x, board.pins[i].y - board.pins[j].y) > 40)
        } }
        #expect(board == TripBoard(points: Array(repeating: spot, count: 4), route: Array(repeating: spot, count: 9)))
    }

    @Test func aTripAcrossTheDateLineStaysTogether() {
        let board = TripBoard(points: [GeoPoint(lat: -17.7, lon: 178), GeoPoint(lat: -13.8, lon: -172)], route: [])
        #expect(board.widthKm < 3000)
        #expect(board.pins[0].x < board.pins[1].x)
    }

    @Test func sixtyDaysStayOnTheBoard() {
        let spot = GeoPoint(lat: 41.16, lon: -8.63)
        let pins = TripBoard(points: Array(repeating: spot, count: 60), route: []).pins
        #expect(pins.allSatisfy { CGRect(origin: .zero, size: TripBoard.size).contains($0) && $0.x.isFinite && $0.y.isFinite })
    }

    @Test func turningKeepsTheMiddleStillAndFlattens() {
        let middle = CGPoint(x: 195, y: 150)
        #expect(TripBoard.project(middle, degrees: 40) == middle)
        let top = TripBoard.project(CGPoint(x: 195, y: 50), degrees: 0)
        #expect(abs(top.y - (150 - 100 * TripBoard.squash)) < 0.001)
        let quarter = TripBoard.project(CGPoint(x: 295, y: 150), degrees: 90)
        #expect(abs(quarter.x - 195) < 0.001 && quarter.y > 150)   // clockwise, like SwiftUI's rotation
    }

    @Test func tilesShowTheBusiestDaysThatHaveRoom() {
        let board = TripBoard(points: stops, route: stops)
        #expect(board.tileDays(photoCounts: [5, 30, 9], limit: 1) == [1])
        #expect(board.tileDays(photoCounts: [5, 30, 9], limit: 2, spacing: 10) == [1, 2])
        #expect(board.tileDays(photoCounts: [5, 30, 9], limit: 3, spacing: 1000) == [1])
    }
}

struct TripCutoutTests {
    private let width = 200, height = 150
    private let water: [UInt8] = [170, 215, 240, 255], ground: [UInt8] = [248, 246, 236, 255]

    private func map(_ isLand: (Int, Int) -> Bool) -> [UInt8] {
        (0..<height).flatMap { y in (0..<width).flatMap { x in isLand(x, y) ? ground : water } }
    }

    @Test func keepsTheIslandAndDropsLinesOnTheWater() {
        let mask = TripCutout.land(rgba: map { x, y in (60..<140).contains(x) && (40..<110).contains(y) || x == 30 }, width: width, height: height)
        #expect(mask[75 * width + 100] == 1)
        #expect(mask[75 * width + 30] == 0)    // a ferry line
        #expect(mask[75 * width + 160] == 0)
    }

    @Test func fillsSignsOnLandAndCutsTheSheetsCorners() {
        let mask = TripCutout.land(rgba: map { x, y in !((99...101).contains(x) && (74...76).contains(y)) }, width: width, height: height)
        #expect(mask[75 * width + 100] == 1)
        #expect(mask[0] == 0 && mask[width * height - 1] == 0)
    }

    @Test func openSeaBecomesAWholeSheet() {
        let mask = TripCutout.land(rgba: map { _, _ in false }, width: width, height: height)
        #expect(mask[75 * width + 100] == 1 && mask[0] == 0)
    }

    @Test func paperIsClearWhereThereIsNoLand() {
        let pixels = map { x, _ in x >= 100 }
        let mask = TripCutout.land(rgba: pixels, width: width, height: height)
        let paper = TripCutout.paper(rgba: pixels, mask: mask, width: width, height: height, streets: false)
        #expect(paper[(75 * width + 50) * 4 + 3] == 0)
        #expect(paper[(75 * width + 150) * 4 + 3] == 255)
    }
}

@MainActor
struct LastTripRoutingTests {
    @Test func castingPushesTheTripAndTheTimelineComesBackToIt() {
        let router = Router()
        router.push(.lastTrip(tripID: "20260912-20260917"))
        router.openAllPhotos(on: LocalClock.date(year: 2026, month: 9, day: 14))
        #expect(router.paths[.home] == [.lastTrip(tripID: "20260912-20260917"), .allPhotos])
        #expect(router.allPhotosDay == LocalClock.date(year: 2026, month: 9, day: 14))
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home) == BackTarget(icon: SpellLore.emblem(.lastTrip), title: "Last trip"))
        router.pop(in: .home)
        #expect(router.paths[.home] == [.lastTrip(tripID: "20260912-20260917")])
    }
}

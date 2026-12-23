import CoreGraphics
import Foundation
import Testing
@testable import immich_native

private let today = LocalClock.date(year: 2026, month: 12, day: 22)
private func photo(_ id: String, _ time: String, _ lat: Double? = nil, _ lon: Double? = nil, city: String? = nil, country: String? = nil,
                   favorite: Bool = false, image: Bool = true, trashed: Bool = false) -> Asset {
    Asset(id: id, fileCreatedAt: ImmichCoding.parseDate("\(time):00Z")!, localOffsetHours: 0, isImage: image, ratio: 1,
          isFavorite: favorite, isTrashed: trashed, city: city, country: country, latitude: lat, longitude: lon)
}

struct TripCoverTests {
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
        #expect(board.widthKm >= TripBoard.minimumWidthKm && board.widthKm < TripBoard.minimumWidthKm * 1.2)
        #expect(board.route == board.pins)   // within a city the line goes from day to day
        for i in board.pins.indices { for j in board.pins.indices where j > i {
            #expect(hypot(board.pins[i].x - board.pins[j].x, board.pins[i].y - board.pins[j].y) > 40)
        } }
        #expect(board == TripBoard(points: Array(repeating: spot, count: 4), route: Array(repeating: spot, count: 9)))
    }

    @Test func theRouteReachesEveryPhotoAndLeavesOutShortDetours() throws {
        let inn = GeoPoint(lat: 40, lon: -100), falls = GeoPoint(lat: 41, lon: -102)
        let corner = GeoPoint(lat: 40.02, lon: -100.02), lane = GeoPoint(lat: 40.18, lon: -100)
        let board = TripBoard(points: [inn, falls], route: [corner, inn, lane, corner, falls, inn], pointDays: [1, 2], routeDays: [1, 1, 1, 1, 2, 2])
        #expect(board.widthKm > TripBoard.cityWidthKm)
        #expect(board.route == [board.pins[0], board.pins[1], board.pins[0]])
        #expect(board.routeDays == [1, 2, 2])
    }

    @Test func daysInOnePlaceStayApartOnTheRoute() {
        let inn = GeoPoint(lat: 40, lon: -100), falls = GeoPoint(lat: 41, lon: -102)
        let board = TripBoard(points: [inn, inn, falls], route: [inn, inn, inn, falls], pointDays: [1, 2, 3], routeDays: [1, 1, 2, 3])
        #expect(board.route == board.pins && board.routeDays == [1, 2, 3])
    }

    @Test func aLongRouteStaysReadable() {
        let route = (0..<900).map { GeoPoint(lat: 40 + Double($0 * 37 % 100) / 25, lon: -100 + Double($0 * 61 % 100) / 25) }
        let board = TripBoard(points: [route[500]], route: route)
        #expect(board.route.count < 900 && board.route.contains(board.pins[0]) && board.route.count == board.routeDays.count)
    }

    @Test func aPhotoMoreKeepsTheSameMap() {
        let board = TripBoard(points: stops, route: stops)
        let more = TripBoard(points: stops, route: stops + [GeoPoint(lat: 37.85, lon: 15.295)])
        #expect(board.world == more.world && board.world.slip(from: more.world) == .identity)
        let elsewhere = TripBoard(points: [GeoPoint(lat: 48.86, lon: 2.35)], route: [])
        #expect(board.world.slip(from: elsewhere.world) == nil)
    }

    @Test func aNearbyMapSlipsToItsPlace() throws {
        let old = TripBoard.WorldRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), new = TripBoard.WorldRect(x: 0.51, y: 0.5, width: 0.1, height: 0.1)
        let slip = try #require(new.slip(from: old))
        #expect(abs(slip.tx + TripBoard.size.width / 10) < 0.001 && abs(slip.ty) < 0.001 && slip.a == 1)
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
        #expect(TripBoard.busiest(board.pins, counts: [5, 30, 9], limit: 1) == [1])
        #expect(TripBoard.busiest(board.pins, counts: [5, 30, 9], limit: 2, spacing: 10) == [1, 2])
        #expect(TripBoard.busiest(board.pins, counts: [5, 30, 9], limit: 3, spacing: 1000) == [1])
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

    @Test func openSeaHasNoLand() {
        let sea = map { _, _ in false }
        let mask = TripCutout.land(rgba: sea, width: width, height: height)
        #expect(!mask.contains(1))
        let paper = TripCutout.seaPaper(rgba: sea, mask: mask, width: width, height: height)
        #expect(paper.sea[(75 * width + 100) * 4 + 3] == 255 && paper.sea[3] == 0)
        #expect(paper.names.allSatisfy { $0 == 0 })
    }

    @Test func riversArePrintedOnTheLand() {
        let inland = map { _, y in abs(y - 75) > 1 }   // a thin river from edge to edge
        let mask = TripCutout.land(rgba: inland, width: width, height: height)
        #expect(mask == TripCutout.sheet(width: width, height: height))
        let paper = TripCutout.landPaper(rgba: inland, mask: mask, width: width, height: height)
        let river = (75 * width + 100) * 4, land = (40 * width + 100) * 4
        #expect(paper[river + 3] == 255 && paper[river] < paper[land])
    }

    @Test func theSeaLiesUnderTheLandWithoutItsNames() {
        var pixels = map { x, _ in x >= 100 }
        for y in 74...76 { for x in 40..<60 { for c in 0..<3 { pixels[(y * width + x) * 4 + c] = 60 } } }   // a name on the water
        let mask = TripCutout.land(rgba: pixels, width: width, height: height)
        let land = TripCutout.landPaper(rgba: pixels, mask: mask, width: width, height: height)
        let water = TripCutout.seaPaper(rgba: pixels, mask: mask, width: width, height: height)
        let name = (75 * width + 50) * 4, open = (30 * width + 50) * 4, ground = (75 * width + 150) * 4
        #expect(land[name + 3] == 0 && land[ground + 3] == 255)
        #expect(water.sea[name + 3] == 255 && water.sea[ground + 3] == 255)
        #expect(abs(Int(water.sea[name]) - Int(water.sea[open])) < 4)
        #expect(water.names[name + 3] == 255 && water.names[open + 3] == 0 && water.names[ground + 3] == 0)
    }

    @Test func aMapWithMissingPiecesLooksUnfinished() {
        #expect(TripCutout.looksUnfinished(rgba: map { _, _ in true }, width: width, height: height))
        #expect(!TripCutout.looksUnfinished(rgba: map { _, _ in false }, width: width, height: height))   // open sea
        #expect(!TripCutout.looksUnfinished(rgba: map { x, y in (x / 4 + y / 4) % 2 == 0 }, width: width, height: height))
    }
}

@MainActor
struct LastTripRoutingTests {
    @Test func castingPushesTheTripAndTheTimelineComesBackToIt() {
        let router = Router()
        let id = UUID()
        router.push(.lastTrip(tripID: id))
        router.openAllPhotos(on: LocalClock.date(year: 2026, month: 9, day: 14))
        #expect(router.paths[.home] == [.lastTrip(tripID: id), .allPhotos])
        #expect(router.allPhotosDay == LocalClock.date(year: 2026, month: 9, day: 14))
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home) == BackTarget(icon: SpellLore.emblem(.lastTrip), title: "Trips"))
        router.pop(in: .home)
        #expect(router.paths[.home] == [.lastTrip(tripID: id)])
    }

    @Test func allTripsAreGoneBackToOrPushed() {
        let router = Router()
        let id = UUID()
        router.push(.trips)
        router.push(.lastTrip(tripID: id))
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home).title == "All trips")
        router.showAllTrips(in: .home)
        #expect(router.paths[.home] == [.trips])
        // A trip that was opened from somewhere else.
        router.paths[.home] = [.lastTrip(tripID: id)]
        router.showAllTrips(in: .home)
        #expect(router.paths[.home] == [.lastTrip(tripID: id), .trips])
    }
}

struct SavedTripPresentationTests {
    @Test func searchByPlaceOrYear() {
        let names: Set<String> = ["Sicily", "Cefalù"]
        func matches(_ query: String) -> Bool {
            TripChoice.matches(query, names: names, start: 20251230, end: 20260102)
        }
        #expect(matches("cefal") && matches(" SICILY ") && matches("2025") && matches("2026"))
        #expect(!matches("2027") && !matches("Rome"))
    }

    @Test func rowsShowDatesWithoutTheYear() {
        func range(_ start: Int, _ end: Int, year: Bool) -> String {
            LocalClock.dayRange(start: LocalClock.dateFromDayKey(start), end: LocalClock.dateFromDayKey(end), showsYear: year)
        }
        #expect(range(20260912, 20260917, year: false) == "Sep 12–17")
        #expect(range(20260912, 20260917, year: true) == "Sep 12–17, 2026")
        #expect(range(20260912, 20260912, year: false) == "Sep 12")
        #expect(range(20260930, 20261002, year: false) == "Sep 30 – Oct 2")
        #expect(range(20251230, 20260102, year: false) == "Dec 30, 2025 – Jan 2, 2026")
    }

    @Test func editDatesAndName() {
        var trip = SavedTrip(name: "", startDay: 20261221, endDay: 20261222)
        #expect(!trip.canSave(today: today))
        trip.name = "City break"
        #expect(trip.canSave(today: today))
        trip.endDay = 20261223
        #expect(!trip.canSave(today: today))
        trip.endDay = 20261220
        #expect(!trip.canSave(today: today))
    }

    @Test func statusAndSubtitleForSavedDatesWithoutPhotos() async {
        let trip = SavedTrip(name: "Porto", startDay: 20260912, endDay: 20260915)
        let story = await TripStory.build(trip, library: TripSuggestions.prepare([]))
        #expect(SpellSubtitle.tripLine(story, today: trip.end) == "Porto · day 4")
        #expect(SpellSubtitle.tripLine(story, today: today) == "Porto · 4 days")
        #expect(SpellSubtitle.tripLine(story, today: LocalClock.date(year: 2029, month: 12)) == "Porto · 3 years ago")
        #expect(SpellSubtitle.lastTrip(trip, photos: story.photoCount) == "\(trip.label) · 0 photos")
        #expect(story.pinDays.isEmpty && TripBoard(story).pins.isEmpty)
    }
}

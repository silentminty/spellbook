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

    @Test func openSeaBecomesAWholeSheet() {
        let mask = TripCutout.land(rgba: map { _, _ in false }, width: width, height: height)
        #expect(mask[75 * width + 100] == 1 && mask[0] == 0)
    }

    @Test func riversDontCrackThePaperAndInlandMapsArePrinted() {
        let inland = map { _, y in abs(y - 75) > 1 }   // a thin river from edge to edge
        let mask = TripCutout.land(rgba: inland, width: width, height: height)
        #expect(mask[75 * width + 100] == 1)
        #expect(mask[75 * width + 20] == 1)
        #expect(TripCutout.isInland(mask, width: width, height: height))
        let coast = TripCutout.land(rgba: map { x, _ in x >= 60 }, width: width, height: height)
        #expect(!TripCutout.isInland(coast, width: width, height: height))

        let paper = TripCutout.paper(rgba: inland, mask: TripCutout.sheet(width: width, height: height), width: width, height: height, print: .colors)
        let river = (75 * width + 100) * 4, land = (40 * width + 100) * 4
        #expect(paper[river + 3] == 255 && paper[river] < paper[land])   // printed, not cut out
    }

    @Test func paperIsClearWhereThereIsNoLand() {
        let pixels = map { x, _ in x >= 100 }
        let mask = TripCutout.land(rgba: pixels, width: width, height: height)
        let paper = TripCutout.paper(rgba: pixels, mask: mask, width: width, height: height, print: .nothing)
        #expect(paper[(75 * width + 50) * 4 + 3] == 0)
        #expect(paper[(75 * width + 150) * 4 + 3] == 255)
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

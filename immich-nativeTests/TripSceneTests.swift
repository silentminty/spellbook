import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct TripSceneTests {
    private func shot(_ id: String, _ day: Int, hour: Double = 12, _ lat: Double?, _ lon: Double?, city: String? = nil) -> Asset {
        Asset(id: id, fileCreatedAt: LocalClock.date(year: 2024, month: 1, day: 1).addingTimeInterval(Double(day) * 86400 + hour * 3600),
              localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false,
              city: city, country: "United States", latitude: lat, longitude: lon)
    }

    private func story(_ photos: [Asset], days: Int) async -> TripStory.Saved {
        let trip = SavedTrip(name: "Trip", startDay: 20240101, endDay: 20240100 + days)
        return await TripStory.build(trip, library: TripSuggestions.prepare(photos))
    }

    private func close(_ story: TripStory.Saved, _ i: Int) -> TripScene? {
        TripScene.day(story.days[i], planeIDs: story.planeIDs, in: .whole(story))
    }

    @Test func eachDayZoomsToWhereItWas() async throws {
        let story = await story([
            shot("spit", 0, hour: 10, 59.60, -151.42, city: "Homer"), shot("harbor", 0, hour: 15, 59.64, -151.55, city: "Homer"),
            shot("park", 1, 63.73, -148.90, city: "Denali"), shot("quiet", 2, nil, nil),
        ], days: 3)
        let whole = TripScene.whole(story)
        #expect(whole.sheets.count == 1 && whole.stands.count == 2)
        let homer = try #require(close(story, 0)), denali = try #require(close(story, 1))
        #expect(homer.sheets[0].board.widthKm < 40 && denali.sheets[0].board.widthKm < 6)
        #expect(whole.sheets[0].board.widthKm > 400)
        #expect(homer.stands.map(\.cover.id) == ["spit", "harbor"] && homer.stands[0].label.hasPrefix("Homer, "))
        #expect(close(story, 2) == nil)   // no place, so the whole map stays
    }

    @Test func aDayAcrossTheWholeTripStaysOnTheWholeMap() async {
        let story = await story([shot("a", 0, hour: 1, 40, -100), shot("b", 0, hour: 20, 43, -96), shot("c", 1, 41, -99)], days: 2)
        #expect(close(story, 0) == nil && close(story, 1) != nil)
    }

    @Test func aDayShowsItsFiveBusiestStopsInOrder() async throws {
        var stops: [Asset] = []
        for i in 0..<7 {
            let lat = 40 + Double(i / 4) * 0.1, lon = -100 + Double(i % 4) * 0.1
            stops.append(shot("\(i)-0", 0, hour: Double(i * 2), lat, lon))
            if i != 2 && i != 4 { stops.append(shot("\(i)-1", 0, hour: Double(i * 2) + 0.1, lat, lon)) }
        }
        let story = await story(stops + [shot("far", 1, 44, -100)], days: 2)
        let day = try #require(close(story, 0))
        #expect(day.stands.map { $0.cover.id.prefix(1) } == ["0", "1", "3", "5", "6"])
    }

    @Test func farawayPartsGetTheirOwnSheets() async {
        let photos = [shot("den", 0, 39.7, -105), shot("anc", 1, hour: 20, 61.2, -149.9), shot("fai", 3, 64.8, -147.7)]
        let whole = TripScene.whole(await story(photos, days: 4))
        #expect(whole.sheets.count == 2 && whole.flights.count == 1 && whole.stands.map(\.cover.id) == ["den", "anc", "fai"])
        let main = whole.sheets[0], side = whole.sheets[1]
        #expect(main.scale > side.scale && side.center.x > main.center.x && side.center.y > main.center.y)   // Denver is southeast
        let board = CGRect(origin: .zero, size: TripBoard.size).insetBy(dx: -1, dy: -1)
        #expect(whole.stands.allSatisfy { board.contains($0.point) })
        // With more than two other parts, one map shows everything.
        let many = (0..<4).map { shot("p\($0)", $0, 40, -170 + Double($0) * 80) }
        #expect(TripScene.whole(await story(many, days: 4)).sheets.count == 1)
    }

    @Test func theStripMarksTripsAndShortensQuietYears() {
        func trip(_ name: String, _ day: Int) -> SavedTrip { SavedTrip(name: name, startDay: day, endDay: day) }
        let map = TripStripMap([trip("Late", 20260912), trip("Early", 20230301), trip("Same", 20260920), trip("Next", 20261105)])
        #expect(map.stops.map { String($0.label.prefix(4)) } == ["Earl", "Late", "Same", "Next"])
        #expect(map.ticks.map(\.month) == [202303, 202304, 202305, 202306, 202606, 202607, 202608, 202609, 202609, 202610, 202611])
        #expect(map.ticks.filter(\.marked).map(\.x) == map.stops.map(\.x) && map.end == map.stops.last?.x)
        #expect(zip(map.ticks, map.ticks.dropFirst()).allSatisfy { $0.x < $1.x })
        #expect(map.nearest(-50) == 0 && map.nearest(map.end + 50) == 3)
        #expect(TripStripMap([]).nearest(0) == nil)
    }

    @Test func aFlickGoesToTheNextTrip() {
        func trip(_ day: Int) -> SavedTrip { SavedTrip(name: "T", startDay: day, endDay: day) }
        let map = TripStripMap([trip(20230301), trip(20260912), trip(20260920), trip(20261105)])
        let x = map.stops.map(\.x)
        // A small flick reaches a trip far away, and never skips one close by.
        #expect(map.landing(from: 0, current: x[0] + 15, rest: x[0] + 60) == 1)
        #expect(map.landing(from: 1, current: x[1] + 40, rest: x[1] + 300) == 2)
        #expect(map.landing(from: 1, current: x[1] - 10, rest: x[1] - 50) == 0)
        // Resting the finger or dragging far settles on the nearest.
        #expect(map.landing(from: 1, current: x[1] + 3, rest: x[1] + 5) == 1)
        #expect(map.landing(from: 3, current: x[0] + 8, rest: x[0]) == 0)
        // The ends hold.
        #expect(map.landing(from: 3, current: x[3], rest: x[3]) == 3)
        #expect(map.landing(from: 0, current: 0, rest: 0) == 0)
        #expect(map.tapped(from: 0, at: x[0] + 30) == 1 && map.tapped(from: 0, at: x[0] + 5) == 0 && map.tapped(from: 0, at: -40) == 0)
    }

    @Test func hiddenSuggestionsStayHiddenWhenTheirDatesGrow() {
        let hidden: Set<String> = ["20260810-20260812"]
        #expect(TripSuggestions.isHidden(startDay: 20260810, endDay: 20260813, hidden: hidden))
        #expect(!TripSuggestions.isHidden(startDay: 20260813, endDay: 20260815, hidden: hidden))
    }
}

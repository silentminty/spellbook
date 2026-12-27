import CoreGraphics
import Foundation
import Testing

@testable import immich_native

private func photo(
    _ id: String, year: Int = 2025, month: Int = 7, day: Int = 2, city: String? = nil, lat: Double? = nil,
    lon: Double? = nil, favorite: Bool = false
) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year, month: month, day: day), localOffsetHours: 0,
        isImage: true, ratio: 1, isFavorite: favorite, isTrashed: false, city: city, latitude: lat, longitude: lon)
}

private let parser = QueryParser(
    people: [("id-Maya", "Maya")], cities: ["Lisbon"], countries: [], firstYear: 2018,
    now: LocalClock.date(year: 2026, month: 12, day: 26))

private func chips(_ text: String) -> [SearchChip] { parser.parse(text).chips }

private func selection(_ text: String) -> SearchFollowUps.Selection {
    SearchFollowUps.Selection(chips: chips(text))!
}

/// The year and cover of each year of the strip. The photos are oldest first, as the person's list is.
private func strip(
    _ photos: [Asset], _ text: String = "maya", removed: Set<String> = [], selected: Int? = nil
) -> [String] {
    SearchShape.years(
        of: photos.map { PersonAsset(asset: $0) }, selection: selection(text), removed: removed, favorites: [:],
        selected: selected
    ).map { "\($0.year) \($0.cover.id)" }
}

/// What the strip does with the words when a year is tapped.
private func tapped(_ year: Int, _ text: String) -> String {
    let yearless = SearchShape.words(withoutYearIn: text, chips: chips(text))
    return SearchShape.words(adding: year, to: yearless, chips: chips(yearless))
}

struct SearchYearStripTests {
    @Test func theLatestSevenYearsAreShownOldestFirst() {
        let photos = (2016...2025).map { photo("p\($0)", year: $0) }
        #expect(strip(photos) == (2019...2025).map { "\($0) p\($0)" })
    }

    @Test func aSelectedYearFurtherBackTakesTheOldestPlace() {
        let photos = (2016...2025).map { photo("p\($0)", year: $0) }
        #expect(strip(photos, selected: 2017).first == "2017 p2017")
        #expect(strip(photos, selected: 2017).count == 7)
    }

    @Test func aFavoriteIsTheCoverElseTheNewest() {
        let photos = [
            photo("old", month: 1, favorite: true), photo("new", month: 9),
            photo("first", year: 2024, month: 2), photo("last", year: 2024, month: 8),
        ].sorted { $0.fileCreatedAt < $1.fileCreatedAt }
        #expect(strip(photos) == ["2024 last", "2025 old"])
    }

    @Test func onlyPhotosThatMatchCount() {
        let photos = [photo("jul", year: 2023), photo("oct", year: 2024, month: 10), photo("gone", year: 2025)]
        #expect(strip(photos, "maya every summer", removed: ["gone"]) == ["2023 jul"])
    }

    @Test func aWinterBelongsToTheYearItBeginsIn() {
        let photos = [photo("jan", year: 2025, month: 1), photo("dec", year: 2025, month: 12)]
        #expect(strip(photos, "maya every winter") == ["2024 jan", "2025 dec"])
    }
}

struct SearchYearWordsTests {
    @Test func aYearTakesThePlaceOfTheOneThere() {
        #expect(tapped(2024, "maya") == "maya 2024")
        #expect(tapped(2024, "maya 2025") == "maya 2024")
        #expect(tapped(2024, "maya two years ago beach") == "maya beach 2024")
        #expect(tapped(2024, "maya yesterday") == "maya 2024")
    }

    @Test func aSeasonStaysAndTheYearIsReadWithIt() {
        #expect(tapped(2024, "maya summer") == "maya summer 2024")
        #expect(tapped(2023, "summer 2024 maya") == "summer 2023 maya")
        #expect(tapped(2024, "last summer maya") == "summer 2024 maya")
        #expect(tapped(2024, "maya may 2025") == "maya every may 2024")
        #expect(chips(tapped(2024, "maya may 2025")).map(\.label) == ["Maya", "May 2024"])
    }

    @Test func punctuationDoesNotHideTheYearOrTheSeason() {
        #expect(tapped(2024, "maya, 2025.") == "maya, 2024")
        #expect(chips(tapped(2024, "summer, maya.")).map(\.label) == ["Maya", "Summer 2024"])
    }

    @Test func theSearchedYearIsTheOneTheDateNames() {
        #expect(SearchShape.year(in: chips("maya summer 2024")) == 2024)
        #expect(SearchShape.year(in: chips("maya last year")) == 2025)
        #expect(SearchShape.year(in: chips("maya summer")) == nil)
        #expect(SearchShape.year(in: chips("maya yesterday")) == nil)
    }
}

struct SearchPlaceMapTests {
    private func map(_ assets: [Asset], removed: Set<String> = []) -> SearchShape.Place? {
        SearchShape.place(
            .init(kind: .city, name: "Lisbon"), in: LibraryOrder.sorted(assets), selection: selection("lisbon"),
            removed: removed,
            favorites: [:])
    }

    @Test func noPhotoWithAPlaceMakesNoMap() {
        #expect(map([photo("a", city: "Lisbon")]) == nil)
        #expect(map([photo("a", city: "Lisbon", lat: 38.7, lon: -9.1)], removed: ["a"]) == nil)
    }

    @Test func photosGatherIntoLightsOnTheBoard() throws {
        let near = (0..<5).map { photo("a\($0)", city: "Lisbon", lat: 38.710, lon: -9.140) }
        let other = [photo("b", city: "Lisbon", lat: 38.690, lon: -9.210)]
        let found = try #require(map(near + other + [photo("c", city: "Porto", lat: 41.1, lon: -8.6)]))
        #expect(found.lights.map(\.count) == [5, 1])
        #expect(found.rounds.count == 2)
        #expect(found.photoIDs == Set((near + other).map(\.id)))
        for light in found.lights {
            #expect(CGRect(origin: .zero, size: TripBoard.size).contains(light.point))
        }
        #expect(abs((found.spot?.place.lat ?? 0) - 38.71) < 0.001)
    }

    @Test func aNamesakeFarAwayIsLeftOffTheMap() throws {
        let here = (0..<3).map { photo("a\($0)", city: "Lisbon", lat: 38.71, lon: -9.14) }
        let there = photo("far", city: "Lisbon", lat: 46.4, lon: -97.7)
        let found = try #require(map(here + [there]))
        #expect(found.lights.map(\.count) == [3])
    }

    private func colorado(_ assets: [Asset]) -> SearchShape.Place? {
        let chip = SearchChip(kind: .state, label: "Colorado", phrase: "Colorado")
        return SearchShape.place(
            .init(kind: .state, name: "Colorado"), in: LibraryOrder.sorted(assets),
            selection: SearchFollowUps.Selection(
                chips: [chip], stateCities: ["Colorado": ["denver", "durango", "aurora"]])!,
            removed: [], favorites: [:])
    }

    @Test func aStateShowsAllItsTownsAndOpensAtlasOverAllOfThem() throws {
        let photos = [
            photo("a", city: "Denver", lat: 39.74, lon: -104.99), photo("b", city: "Denver", lat: 39.74, lon: -104.99),
            photo("c", city: "Durango", lat: 37.27, lon: -107.88),
        ]
        // Lisbon is no town of it, and the other Aurora is in Brazil.
        let others = [
            photo("l", city: "Lisbon", lat: 38.71, lon: -9.14), photo("n", city: "Aurora", lat: -6.94, lon: -38.97),
        ]
        let found = try #require(colorado(photos + others))
        #expect(found.lights.map(\.count) == [2, 1])
        #expect(found.photoIDs == ["a", "b", "c"])
        let spot = try #require(found.spot)
        #expect(spot.place.distanceKm(to: GeoPoint(lat: 38.5, lon: -106.4)) < 80)
        let across = 402 / spot.camera(side: 402).scale * Atlas.earthRadius / 1000
        #expect(across > 400 && across < 1500)
    }

    @Test func aStateWithOneTownStillShowsSomeOfTheState() throws {
        let found = try #require(colorado([photo("a", city: "Denver", lat: 39.74, lon: -104.99)]))
        #expect(found.board.widthKm >= 145)
    }

    @Test func aSearchIsAboutItsSmallestPlace() {
        func area(_ kinds: [SearchChip.Kind]) -> SearchShape.Area.Kind? {
            let chips = kinds.map { SearchChip(kind: $0, label: "x", phrase: "x") }
            return SearchShaping.place(in: SearchFollowUps.Selection(chips: chips, stateCities: ["x": []]))?.kind
        }
        #expect(area([.country]) == .country)
        #expect(area([.country, .state]) == .state)
        #expect(area([.state, .city]) == .city)
        #expect(area([.state, .person(id: "p")]) == nil)
        // Until its cities are known, nothing is counted.
        #expect(SearchFollowUps.Selection(chips: [SearchChip(kind: .state, label: "x", phrase: "x")]) == nil)
    }

    @Test func theNewestTwoTripsThatTouchItAreOffered() {
        let trips = [1, 2, 3, 4].map { SavedTrip(name: "t\($0)", startDay: 2025_0100 + $0, endDay: 2025_0100 + $0) }
        let found = SearchShape.trips(trips, touching: ["x"]) { trip in
            trip.name == "t3" ? [] : [photo("x")]
        }
        #expect(found.map(\.name) == ["t4", "t2"])
    }
}

struct SearchNewestTests {
    @Test func rowsThatJoinAboveMoveTheOnesShown() {
        let old = (0..<12).map { "p\($0)" }
        let new = ["a", "b", "c", "d"] + old
        #expect(SearchShape.rowsAdded(above: 2, columns: 3, from: old, to: new) == 1)
        #expect(SearchShape.rowsAdded(above: 0, columns: 3, from: old, to: new) == 0)
        #expect(SearchShape.rowsAdded(above: 2, columns: 3, from: old, to: old + ["a"]) == 0)
    }
}

import CoreGraphics
import Foundation
import Testing

@testable import immich_native

private func photo(
    _ id: String, year: Int = 2025, month: Int = 7, day: Int = 1, city: String? = nil, latitude: Double? = nil,
    longitude: Double? = nil, favorite: Bool = false, isImage: Bool = true
) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year, month: month, day: day), localOffsetHours: 0,
        isImage: isImage, ratio: 1, isFavorite: favorite, isTrashed: false, city: city, latitude: latitude,
        longitude: longitude)
}

private func person(_ name: String, count: Int = 1) -> PersonInfo {
    PersonInfo(id: "id-\(name)", name: name, assetCount: count)
}

private let now = LocalClock.date(year: 2026, month: 12, day: 26)

private func make(
    _ assets: [Asset] = [], people: [PersonInfo] = [], recent: [String] = [], home: GeoPoint? = nil,
    looks: [String: [SearchBubble.Photo]] = [:], removed: Set<String> = [], favorites: [String: Bool] = [:]
) -> [SearchBubble] {
    SearchBubbles.make(
        .init(
            assets: LibraryOrder.sorted(assets), removed: removed, favorites: favorites, people: people,
            recentPeople: recent, home: home, looks: looks, now: now, timeZone: TimeZone(secondsFromGMT: 0)!))
}

private func labels(_ bubbles: [SearchBubble], _ kind: (SearchBubble.Kind) -> Bool) -> [String] {
    bubbles.filter { kind($0.kind) }.map(\.label)
}

private func isPerson(_ kind: SearchBubble.Kind) -> Bool { if case .person = kind { true } else { false } }

struct SearchBubblesTests {
    @Test func peopleOpenedLatelyComeFirstThenByNumberOfPhotos() {
        let named = [
            person("Maya", count: 90), person("Sam", count: 50), person("", count: 40), person("Leo", count: 30),
            person("Ana", count: 20), person("Bo", count: 10),
        ]
        let bubbles = make(people: named, recent: ["id-Leo", "id-gone"])
        #expect(labels(bubbles, isPerson) == ["Leo", "Maya", "Sam", "Ana"])
        #expect(bubbles.first?.words == "leo")
        #expect(bubbles.first?.size == 132)
    }

    @Test func thePlaceNearestHomeIsLeftOut() {
        let assets =
            (0..<5).map { photo("h\($0)", city: "Home Town", latitude: 40.7, longitude: -74.0) }
            + (0..<4).map { photo("t\($0)", city: "Tokyo", latitude: 35.7, longitude: 139.7) }
            + (0..<3).map { photo("p\($0)", city: "Porto", latitude: 41.1, longitude: -8.6) }
            + (0..<2).map { photo("m\($0)", city: "Madrid", latitude: 40.4, longitude: -3.7) }
            + [photo("s", city: "Sicily", latitude: 37.5, longitude: 14.0)]
        let home = GeoPoint(lat: 40.71, lon: -74.01)
        #expect(labels(make(assets, home: home)) { $0 == .city } == ["Tokyo", "Porto", "Madrid"])
        #expect(labels(make(assets)) { $0 == .city } == ["Home Town", "Tokyo", "Porto"])
    }

    @Test func aPlaceShowsAFavoriteElseItsNewestPhoto() {
        let assets = [
            photo("old-favorite", year: 2020, city: "Tokyo", favorite: true),
            photo("new", year: 2025, city: "Tokyo"),
            photo("video", year: 2026, city: "Tokyo", isImage: false),
        ]
        let place = { (bubbles: [SearchBubble]) in bubbles.first { $0.kind == .city }?.photo?.id }
        #expect(place(make(assets)) == "old-favorite")
        #expect(place(make(assets, favorites: ["old-favorite": false])) == "new")
        #expect(place(make(assets, removed: ["old-favorite", "new"])) == "video")
    }

    @Test func theSeasonAndTheOneBeforeItComeWhenThereArePhotos() {
        // December is winter, and the season before it is fall.
        let both = make([photo("w", month: 1), photo("f", month: 10), photo("s", month: 7)])
        #expect(labels(both) { $0 == .season } == ["Winter", "Fall"])
        #expect(labels(make([photo("s", month: 7)])) { $0 == .season } == [])
    }

    @Test func theMonthIsTheCalendarsMonth() {
        for year in [1899, 1969, 2000, 2024, 2100] {
            for month in 1...12 {
                let first = LocalClock.date(year: year, month: month)
                #expect(SearchBubbles.month(first) == month)
                #expect(SearchBubbles.month(first.addingTimeInterval(-1)) == (month + 10) % 12 + 1)
            }
        }
        #expect((1...12).map { SearchBubbles.season(month: $0) } == [3, 3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3])
    }

    @Test func aLookComesOnceItHasAPhotoThatIsStillThere() {
        let looks = ["snow": [SearchBubble.Photo(id: "a")], "beach": [.init(id: "gone"), .init(id: "a")], "food": []]
        let bubbles = make(looks: looks, removed: ["gone"])
        #expect(labels(bubbles) { $0 == .look } == ["Beach", "Snow"])
        #expect(bubbles.map(\.photo?.id) == ["a", "a"])
    }

    @Test func thereAreElevenAtMostAndTheLooksAreTheRest() {
        let assets =
            ["Tokyo", "Porto", "Madrid", "Paris"].enumerated().map { photo("c\($0.offset)", city: $0.element) }
            + [photo("w", month: 1), photo("f", month: 10)]
        let looks = Dictionary(
            uniqueKeysWithValues: SearchBubbles.looks.map { ($0, [SearchBubble.Photo(id: $0)]) })
        let bubbles = make(assets, people: ["Maya", "Sam", "Leo", "Ana"].map { person($0) }, looks: looks)
        #expect(
            bubbles.map(\.label) == [
                "Maya", "Madrid", "Winter", "Sam", "Paris", "Leo", "Fall", "Porto", "Ana", "Beach", "Snow",
            ])
    }

    @Test func nothingToMakeThemFromGivesNoBubbles() {
        #expect(make() == [])
    }

    @Test func aHundredThousandPhotosTakeNoTime() {
        let cities = ["Tokyo", "Porto", "Madrid", "Paris", nil]
        let start = LocalClock.date(year: 2000)
        let assets = (0..<100_000).map { number in
            Asset(
                id: "\(number)", fileCreatedAt: start.addingTimeInterval(Double(100_000 - number) * 7_000),
                localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: number % 90 == 0, isTrashed: false,
                city: cities[number % cities.count], latitude: 35, longitude: 139)
        }
        let input = SearchBubbles.Input(assets: assets, people: [], home: GeoPoint(lat: 0, lon: 0))
        let time = ContinuousClock().measure { _ = SearchBubbles.make(input) }
        #expect(time < .milliseconds(300))
    }
}

struct SearchBubbleLayoutTests {
    /// The sizes of a full start page, the likeliest first.
    private let sizes: [CGFloat] = [132, 140, 112, 108, 112, 96, 88, 92, 88, 108, 100]

    /// Widths of iPhones and the height left for bubbles on each.
    private let screens: [(width: CGFloat, height: CGFloat)] = [
        (375, 540), (393, 540), (402, 560), (430, 610), (440, 640),
    ]

    private func expectClear(_ spots: [SearchBubbleLayout.Spot], width: CGFloat, height: CGFloat) {
        // Two neighbors can drift toward each other.
        let room = 2 * SearchBubbleLayout.drift
        for (index, spot) in spots.enumerated() {
            let radius = spot.diameter / 2
            #expect(spot.center.x - radius >= 0 && spot.center.x + radius <= width)
            #expect(spot.center.y - radius >= SearchBubbleLayout.drift)
            #expect(spot.center.y + radius <= height - SearchBubbleLayout.drift)
            for other in spots[(index + 1)...] {
                let apart = hypot(spot.center.x - other.center.x, spot.center.y - other.center.y)
                #expect(apart >= radius + other.diameter / 2 + room)
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3, 4])
    func allFitOnEveryIPhoneWithoutOverlap(screen: Int) {
        let (width, height) = screens[screen]
        let spots = SearchBubbleLayout.place(sizes, width: width - 16, height: height)
        #expect(spots.count == sizes.count)
        #expect(spots.allSatisfy { $0.diameter >= 80 && $0.diameter <= 140 })
        expectClear(spots, width: width - 16, height: height)
    }

    @Test func theSameInputGivesTheSameSpots() {
        let first = SearchBubbleLayout.place(sizes, width: 386, height: 560)
        #expect(first == SearchBubbleLayout.place(sizes, width: 386, height: 560))
    }

    @Test func largeTextGivesFewerAndLargerBubbles() {
        let spots = SearchBubbleLayout.place(sizes, width: 386, height: 560, textScale: 1.4)
        #expect(spots.count < sizes.count && !spots.isEmpty)
        #expect(spots[0].diameter > 140)
        expectClear(spots, width: 386, height: 560)
    }

    @Test func aShortPageKeepsTheLikeliest() {
        let spots = SearchBubbleLayout.place(sizes, width: 850, height: 340)
        #expect(!spots.isEmpty)
        expectClear(spots, width: 850, height: 340)
        #expect(SearchBubbleLayout.place(sizes, width: 386, height: 40).isEmpty)
        #expect(SearchBubbleLayout.place([], width: 386, height: 560).isEmpty)
    }

    @Test(arguments: [0, 1, 2, 3, 4])
    func aSelectedBubbleKeepsItsPlaceAboveTheSheet(screen: Int) {
        let width = screens[screen].width - 16
        // What is left above the sheet isn't enough for all of them.
        let spots = SearchBubbleLayout.place(sizes, keeping: [10, 9], width: width, height: 330)
        #expect(spots.count < sizes.count)
        #expect(spots[10] != nil && spots[9] != nil)
        #expect(spots[0] != nil)
        expectClear(spots.sorted { $0.key < $1.key }.map(\.value), width: width, height: 330)
    }

    @Test func nothingKeptIsTheUsualLayout() {
        let spots = SearchBubbleLayout.place(sizes, keeping: [], width: 386, height: 340)
        #expect(
            spots.sorted { $0.key < $1.key }.map(\.value) == SearchBubbleLayout.place(sizes, width: 386, height: 340))
        #expect(spots.keys.sorted() == Array(0..<spots.count))
    }

    @Test(arguments: 1...11)
    func fewBubblesStayClearToo(count: Int) {
        let spots = SearchBubbleLayout.place(Array(sizes.prefix(count)), width: 359, height: 540)
        #expect(spots.count == count)
        expectClear(spots, width: 359, height: 540)
    }
}

struct SearchBubbleSelectionTests {
    private let parser = QueryParser(
        people: [(id: "id-Maya", name: "Maya"), (id: "id-Ana", name: "Ana"), (id: "id-AM", name: "Ana Maria")],
        cities: ["Tokyo", "New York"], countries: ["Japan"])

    private func model() -> SearchModel {
        let parser = parser
        return SearchModel(
            source: SearchSource(
                smart: { _ in SearchAssetsPageDTO(items: [], nextCursor: nil) },
                metadata: { _ in SearchAssetsPageDTO(items: [], nextCursor: nil) }, people: { _ in [] },
                parser: { parser }, remember: { _ in }),
            // Nothing is sent while a test runs.
            typingPause: .seconds(600))
    }

    private func bubble(_ kind: SearchBubble.Kind, _ words: String) -> SearchBubble {
        SearchBubble(kind: kind, label: words.capitalized, words: words, size: 100)
    }

    @Test func dictatedWordsSelectTheirBubbles() {
        let model = model()
        let (maya, beach) = (bubble(.person(id: "id-Maya"), "maya"), bubble(.look, "beach"))
        model.text = "Maya, beach."
        #expect(model.isSelected(maya) && model.isSelected(beach))
        #expect(model.selections.map(\.name) == ["Maya", "Beach"])
        model.toggle(beach)
        #expect(model.text == "Maya,")
        model.removeChip(model.chips[0])
        #expect(model.text.isEmpty)
    }

    @Test func tapsAddAndTakeOutWords() {
        let model = model()
        let maya = bubble(.person(id: "id-Maya"), "maya")
        let york = bubble(.city, "new york")
        let summer = bubble(.season, "summer")
        let beach = bubble(.look, "beach")
        for bubble in [maya, york, summer, beach] { model.toggle(bubble) }
        #expect(model.text == "maya new york summer beach")
        #expect([maya, york, summer, beach].allSatisfy(model.isSelected))
        #expect(model.remainder == "beach")
        model.toggle(york)
        #expect(model.text == "maya summer beach")
        for bubble in [maya, summer, beach] { model.toggle(bubble) }
        #expect(model.text.isEmpty)
        #expect(!model.isSelected(maya))
    }

    @Test func typingSelectsABubbleAndATapTakesOutWhatWasTyped() {
        let model = model()
        model.type("Maya last Summer in new york")
        let maya = bubble(.person(id: "id-Maya"), "maya")
        let summer = bubble(.season, "summer")
        #expect(model.isSelected(maya))
        #expect(model.isSelected(summer))
        #expect(model.isSelected(bubble(.city, "new york")))
        #expect(!model.isSelected(bubble(.city, "tokyo")))
        model.toggle(summer)
        #expect(model.text == "Maya in new york")
        model.toggle(maya)
        #expect(model.text == "in new york")
    }

    @Test func fallIsAlsoAutumn() {
        let model = model()
        model.type("every autumn")
        let fall = bubble(.season, "fall")
        #expect(model.isSelected(fall))
        model.toggle(fall)
        #expect(model.text.isEmpty)
    }

    @Test func aNameInsideALongerNameIsSomeoneElse() {
        let model = model()
        model.type("ana maria")
        #expect(!model.isSelected(bubble(.person(id: "id-Ana"), "ana")))
        #expect(model.isSelected(bubble(.person(id: "id-AM"), "ana maria")))
    }

    @Test func onlyWholeWordsAreTakenOut() {
        #expect(SearchBubble.removing("ana", from: "banana Ana anagram") == "banana anagram")
        #expect(SearchBubble.removing("new york", from: "New  York new york") == "new york")
        #expect(SearchBubble.removing("tokyo", from: "snow") == "snow")
    }

    @Test func typedWordsAskForTheFullPageAndTappedOnesDont() {
        let model = model()
        model.toggle(bubble(.look, "beach"))
        #expect(model.openings == 0)
        // The field is tapped with words in it, then they are searched for.
        model.startEditing()
        #expect(model.openings == 1)
        model.submit()
        #expect(model.openings == 2)
        model.toggle(bubble(.look, "snow"))
        model.retry()
        #expect(model.openings == 2)
        model.type("beach snow dog")
        #expect(model.openings == 3)
        model.type("")
        model.startEditing()
        model.submit()
        #expect(model.openings == 3)
    }

    @Test func aBubbleSearchesInSmartMode() {
        let model = model()
        model.mode = .filename
        model.toggle(bubble(.city, "tokyo"))
        #expect(model.mode == .smart)
        #expect(model.chips.map(\.label) == ["Tokyo"])
    }
}

/// Answers the looks' searches, and notes what was asked.
private final class Looks {
    var asked: [String] = []
    var failing: Set<String> = []
    var day = 20261226

    func store(_ defaults: UserDefaults) -> SearchLooksStore {
        SearchLooksStore(server: URL(string: "http://test")!, defaults: defaults, today: { self.day }) { look in
            try await self.search(look)
        }
    }

    private func search(_ look: String) throws -> [SearchBubble.Photo] {
        asked.append(look)
        if failing.contains(look) { throw URLError(.notConnectedToInternet) }
        return [SearchBubble.Photo(id: "\(look)-\(day)")]
    }
}

struct SearchLooksStoreTests {
    private let defaults = UserDefaults(suiteName: "looks-\(UUID().uuidString)")!

    @Test func eachLookIsAskedOnceADayAndKept() async {
        let looks = Looks()
        let store = looks.store(defaults)
        store.refresh()
        store.refresh()
        await store.finish()
        #expect(looks.asked == SearchBubbles.looks)
        #expect(store.photos["beach"]?.first?.id == "beach-20261226")

        let later = looks.store(defaults)
        #expect(later.photos == store.photos)
        later.refresh()
        await later.finish()
        #expect(looks.asked.count == SearchBubbles.looks.count)

        looks.day += 1
        later.refresh()
        await later.finish()
        #expect(looks.asked.count == 2 * SearchBubbles.looks.count)
        #expect(later.photos["beach"]?.first?.id == "beach-20261227")
    }

    @Test func aFailedSearchIsAskedAgain() async {
        let looks = Looks()
        looks.failing = ["snow"]
        let store = looks.store(defaults)
        store.refresh()
        await store.finish()
        #expect(looks.asked == ["beach", "snow"])
        #expect(store.photos.keys.sorted() == ["beach"])

        looks.failing = []
        store.refresh()
        await store.finish()
        #expect(looks.asked.dropFirst(2) == SearchBubbles.looks.dropFirst()[...])
        #expect(store.photos.count == SearchBubbles.looks.count)
    }
}

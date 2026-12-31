import CoreGraphics
import Foundation
import Testing

@testable import SpellBook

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
    looks: [String: [SearchBubble.Photo]] = [:], removed: Set<String> = [], favorites: [String: Bool] = [:],
    habits: SearchHabits.Summary = .init(), now: Date = now, amount: SearchBubbles.Amount = .phone
) -> [SearchBubble] {
    SearchBubbles.make(
        .init(
            assets: LibraryOrder.sorted(assets), amount: amount, removed: removed, favorites: favorites, people: people,
            recentPeople: recent, home: home, looks: looks, habits: habits, now: now,
            timeZone: TimeZone(secondsFromGMT: 0)!))
}

private func labels(_ bubbles: [SearchBubble], _ kind: (SearchBubble.Kind) -> Bool) -> [String] {
    bubbles.filter { kind($0.kind) }.map(\.label)
}

private func isPerson(_ kind: SearchBubble.Kind) -> Bool { if case .person = kind { true } else { false } }

struct SearchBubblesTests {
    @Test func peopleOpenedLatelyComeFirstThenByNumberOfPhotos() {
        let named = [
            person("Maya", count: 90), person("Sam", count: 50), person("", count: 40), person("Leo", count: 30),
            person("Ana", count: 20), person("Bo", count: 9),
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

    @Test func seasonsHaveNoBubble() {
        #expect(make([photo("w", month: 1), photo("f", month: 10), photo("s", month: 7)]).isEmpty)
    }

    @Test func aLookComesOnceItHasAPhotoThatIsStillThere() {
        let looks = ["snow": [SearchBubble.Photo(id: "a")], "beach": [.init(id: "gone"), .init(id: "a")], "food": []]
        let bubbles = make(looks: looks, removed: ["gone"])
        #expect(labels(bubbles) { $0 == .look } == ["Beach", "Snow"])
        #expect(bubbles.map(\.photo?.id) == ["a", "a"])
    }

    private let newYork = GeoPoint(lat: 40.7, lon: -74)
    /// A day without Christmas.
    private let june = LocalClock.date(year: 2026, month: 6, day: 15)

    /// The city nearest home is never offered.
    private let atHome = photo("home", year: 2020, city: "Newark", latitude: 40.7, longitude: -74)

    private func photos(
        _ count: Int, _ city: String, year: Int, month: Int, day: Int, latitude: Double = 38.7
    ) -> [Asset] {
        (0..<count).map {
            photo(
                "\(city)-\(year)-\(month)-\($0)", year: year, month: month, day: day, city: city, latitude: latitude,
                longitude: -9)
        }
    }

    @Test func aFullPageIsHalfTheSameAndHalfOfTheDay() {
        let assets =
            photos(30, "Porto", year: 2025, month: 1, day: 5) + photos(20, "Madrid", year: 2025, month: 1, day: 5)
            + photos(4, "Paris", year: 2023, month: 6, day: 17) + photos(3, "Rome", year: 2026, month: 6, day: 5)
            + photos(12, "Oslo", year: 2019, month: 2, day: 1)
            + photos(15, "Vienna", year: 2025, month: 1, day: 5) + [atHome]
            + photos(2, "Bern", year: 2024, month: 4, day: 1)
        let people = ["Maya", "Sam", "Leo", "Ana"].map { person($0) }
        let looks = ["dog": [SearchBubble.Photo(id: "d")], "sunset": [.init(id: "s")]]
        let bubbles = make(assets, people: people, home: newYork, looks: looks, now: june)
        #expect(
            bubbles.map(\.label) == [
                "Maya", "Porto", "Paris", "Sam", "Rome", "Oslo", "Leo", "Madrid", "Vienna", "Sunset", "Dog",
            ])
        #expect(bubbles.map(\.size) == [132, 140, 112, 108, 112, 96, 88, 92, 88, 108, 100])
        // A quiet day has more of the usual.
        let usual = make(assets.filter { ["Porto", "Madrid"].contains($0.city) }, people: people, now: june)
        #expect(usual.map(\.label) == ["Maya", "Porto", "Sam", "Leo", "Madrid", "Ana"])
    }

    @Test func padStartsWithThePhoneThenAddsLooksPeoplePlacesAndTheOtherSurprise() throws {
        var assets = [atHome]
        for (index, city) in ["Porto", "Madrid", "Vienna", "Oslo", "Bern", "Milan", "Athens"].enumerated() {
            assets += photos(30 - index, city, year: 2020, month: 1, day: 5)
        }
        assets += photos(4, "Paris", year: 2023, month: 6, day: 17)
        assets += photos(3, "Rome", year: 2026, month: 6, day: 5)
        let people = (1...10).map { person("Person \($0)", count: 40) }
        let looks = Dictionary(
            uniqueKeysWithValues: SearchLooks.words.prefix(4).map { ($0, [SearchBubble.Photo(id: $0)]) })
        let phone = make(assets, people: people, home: newYork, looks: looks, now: june)
        let pad = make(assets, people: people, home: newYork, looks: looks, now: june, amount: .pad)
        #expect(phone.count == 11)
        #expect(Array(pad.prefix(11)) == phone)
        try #require(pad.count == 18)
        #expect(Set(pad.map(\.id)).count == pad.count)
        #expect(pad[11...12].allSatisfy { $0.kind == .look })
        #expect(pad[13...15].allSatisfy { isPerson($0.kind) })
        #expect(pad[16...17].allSatisfy { $0.kind == .city })

        // With only the phone's two looks there is room for the opposite surprise.
        let two = Dictionary(
            uniqueKeysWithValues: SearchLooks.words.prefix(2).map { ($0, [SearchBubble.Photo(id: $0)]) })
        let both = make(assets, people: people, home: newYork, looks: two, now: june, amount: .pad)
        let surprises = both.filter { $0.size == 96 }
        #expect(labels(surprises, isPerson).count == 1)
        #expect(labels(surprises) { $0 == .city }.count == 1)
    }

    @Test func padFillsGapsWithPeopleThenCitiesAndStopsWhenTheyRunOut() {
        let people = (1...12).map { person("Person \($0)") }
        let cities = (1...12).map { photo("p\($0)", city: "City \($0)") }
        let pad = make(cities, people: people, amount: .pad)
        #expect(pad.count == 18)
        #expect(labels(pad, isPerson).count == 12)
        #expect(labels(pad) { $0 == .city }.count == 6)
        #expect(Set(pad.map(\.id)).count == 18)
        let few = make([photo("a", city: "Lisbon")], people: [person("Maya")], amount: .pad)
        #expect(few.map(\.label) == ["Maya", "Lisbon"])
    }

    @Test func christmasComesWithItsDays() {
        let assets = [photo("tree", year: 2024, month: 12, day: 24)]
        func has(_ month: Int, _ day: Int) -> Bool {
            make(assets, now: LocalClock.date(year: 2026, month: month, day: day)).contains { $0.words == "christmas" }
        }
        #expect(!has(12, 14) && has(12, 15) && has(12, 31) && !has(1, 1))
        #expect(!make([photo("a", month: 12, day: 2)]).contains { $0.words == "christmas" })
    }

    @Test func thisTimeOfYearReachesOverNewYear() {
        let usual =
            photos(9, "Porto", year: 2025, month: 5, day: 1) + photos(8, "Rome", year: 2025, month: 5, day: 1)
            + photos(7, "Bern", year: 2025, month: 5, day: 1)
        let more = photos(6, "Faro", year: 2025, month: 5, day: 1)
        let assets = usual + more + photos(3, "Oslo", year: 2024, month: 12, day: 31) + [atHome]
        let now = LocalClock.date(year: 2027, month: 1, day: 2)
        #expect(make(assets, home: newYork, now: now)[1].label == "Oslo")
        // Around home it is no trip.
        #expect(!make(assets, home: GeoPoint(lat: 38.9, lon: -9), now: now).contains { $0.label == "Oslo" })
    }

    @Test func aSurpriseIsTheSameAllDayAndNeverSomeoneSeenLately() {
        let people = (0..<30).map { person("P\($0)", count: 50 - $0) }
        func surprise(_ day: Int, habits: SearchHabits.Summary = .init()) -> String? {
            make(
                people: people, recent: ["id-P9"], habits: habits,
                now: LocalClock.date(year: 2026, month: 6, day: day)
            ).first { $0.size == 96 }?.label
        }
        let month = (1...30).compactMap { surprise($0) }
        #expect(month.count == 30 && Set(month).count > 10)
        #expect(month == (1...30).compactMap { surprise($0) })
        #expect(Set(month).isDisjoint(with: ["P0", "P1", "P2", "P9"]))
        let searched = SearchHabits.Summary(recent: [.person(id: "id-\(month[0])")])
        #expect(surprise(1, habits: searched) != month[0])
    }

    @Test func whatIsSearchedForOftenComesFirstButOnlyOneOfEach() {
        let assets =
            photos(9, "Porto", year: 2025, month: 1, day: 5) + photos(5, "Madrid", year: 2025, month: 1, day: 5)
            + photos(1, "Rome", year: 2025, month: 1, day: 5) + photos(1, "Bern", year: 2025, month: 1, day: 5)
        let terms: [SearchHabit.Term] = [
            .person(id: "id-Ana"), .person(id: "id-Leo"), .city("Rome"), .city("Bern"), .word("guitar"), .word("cake"),
        ]
        let often = terms.map { SearchHabit(term: $0, days: [], photo: .init(id: "g")) }
        let bubbles = make(
            assets, people: ["Maya", "Sam", "Leo", "Ana"].map { person($0) },
            looks: ["dog": [.init(id: "d")], "sunset": [.init(id: "s")]], habits: .init(often: often), now: june)
        #expect(labels(bubbles, isPerson) == ["Ana", "Maya", "Sam", "Leo"])
        #expect(labels(bubbles) { $0 == .city } == ["Rome", "Porto", "Madrid"])
        #expect(labels(bubbles) { $0 == .look } == ["Guitar", "Sunset"])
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

    @Test func padBubblesGrowTogetherAndStayApartInsideTheWindow() {
        let all = sizes + [96, 96, 88, 88, 88, 88, 96]
        let windows: [(CGFloat, CGFloat)] = [
            (744, 1133), (820, 1180), (834, 1194), (1032, 1376),
            (1133, 744), (1180, 820), (1194, 834), (1376, 1032),
        ]
        for (width, height) in windows {
            let room = width - 16
            let start = height - 320
            let spots = SearchBubbleLayout.place(all, width: room, height: start, grow: true)
            #expect(spots.count == 18)
            #expect(spots.allSatisfy { $0.diameter <= 230 })
            for (spot, size) in zip(spots, all) {
                #expect(spot.diameter >= size && spot.diameter <= size * 1.7)
            }
            expectClear(spots, width: room, height: start)
            let above = height * 0.6 - 138
            let board = SearchBubbleLayout.place(all, keeping: [17], width: room, height: above, grow: true)
            #expect(board[17] != nil)
            expectClear(Array(board.values), width: room, height: above)
        }
    }

    @Test func growthStopsAtBothLimitsAndThePhoneKeepsItsSizes() {
        let large = SearchBubbleLayout.place(sizes, width: 1360, height: 1032, grow: true)
        #expect(large.map(\.diameter) == sizes.map { min(230, $0 * 1.7) })
        let phone = SearchBubbleLayout.place(sizes, width: 386, height: 560)
        #expect(phone.map(\.diameter) == sizes)
        #expect(phone.first.map { abs($0.center.x - 93.5652) < 0.001 } == true)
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
    var isFailing = false
    /// The looks the library has.
    var library = Set(SearchLooks.words)
    var day = 20_261_226

    func store(_ defaults: UserDefaults, amount: SearchBubbles.Amount = .phone) -> SearchLooksStore {
        SearchLooksStore(
            server: URL(string: "http://test")!, defaults: defaults, perDay: amount.looksPerDay,
            asksPerDay: amount.asksPerDay, today: { self.day },
            search: { try await self.search($0) }, shows: { look, _ in self.library.contains(look) })
    }

    private func search(_ look: String) throws -> [SearchBubble.Photo] {
        if isFailing { throw URLError(.notConnectedToInternet) }
        asked.append(look)
        return [SearchBubble.Photo(id: "\(look)-\(day)")]
    }
}

struct SearchLooksStoreTests {
    private let defaults = UserDefaults(suiteName: "looks-\(UUID().uuidString)")!
    private let looks = Looks()

    /// Search opens on the store's day, and what it asks for has arrived.
    private func open(_ store: SearchLooksStore) async -> Set<String> {
        store.refresh()
        let shown = Set(store.photos.keys)
        await store.finish()
        return shown
    }

    @Test func padKeepsFourLooksAndAsksAtMostTwelveTimes() async {
        let store = looks.store(defaults, amount: .pad)
        _ = await open(store)
        #expect(store.photos.count == 4)
        #expect(looks.asked.count == 4)
        let again = await open(looks.store(defaults, amount: .pad))
        #expect(again == Set(store.photos.keys))
        #expect(looks.asked.count == 4)
        looks.library = []
        looks.day += 1
        _ = await open(store)
        _ = await open(store)
        #expect(looks.asked.count == 16)
    }

    @Test func padHonorsTwoLooksAlreadyPickedToday() async {
        _ = await open(looks.store(defaults))
        let shown = await open(looks.store(defaults, amount: .pad))
        #expect(shown.count == 2 && looks.asked.count == 2)
    }

    @Test func twoADayAreAskedForOnceAndKept() async {
        let store = looks.store(defaults)
        #expect(await open(store).isEmpty)
        // The first time they are shown as soon as they are there.
        let first = Set(store.photos.keys)
        #expect(first.count == 2 && looks.asked.count == 2)
        #expect(await open(store) == first)
        #expect(await open(looks.store(defaults)) == first)
        #expect(looks.asked.count == 2)
    }

    @Test func newOnesWaitUntilSearchOpensAgain() async {
        let store = looks.store(defaults)
        _ = await open(store)
        let first = Set(store.photos.keys)
        looks.day += 1
        #expect(await open(store) == first)
        #expect(Set(store.photos.keys) == first)
        let second = await open(store)
        #expect(second.count == 2 && second.isDisjoint(with: first))
        #expect(looks.asked.count == 4)
    }

    @Test func allOfThemHaveTheirTurn() async {
        let store = looks.store(defaults)
        var seen = Set<String>()
        for day in 1...14 {
            looks.day = 20_260_600 + day
            _ = await open(store)
            seen.formUnion(await open(store))
        }
        #expect(seen == Set(SearchLooks.words))
    }

    @Test func aLookTheLibraryDoesNotShowGetsNoBubbleAndIsLeftAlone() async {
        looks.library = ["beach"]
        let store = looks.store(defaults)
        for day in 1...6 {
            looks.day = 20_260_600 + day
            let before = looks.asked.count
            _ = await open(store)
            #expect(looks.asked.count - before <= store.asksPerDay)
            #expect(Set(store.photos.keys).isSubset(of: ["beach"]))
        }
        #expect(await open(store) == ["beach"])
        #expect(looks.asked.filter { $0 != "beach" }.count == SearchLooks.words.count - 1)
    }

    @Test func aFailedSearchIsAskedAgain() async {
        looks.isFailing = true
        let store = looks.store(defaults)
        #expect(await open(store).isEmpty)
        #expect(store.photos.isEmpty)
        looks.isFailing = false
        _ = await open(store)
        #expect(store.photos.count == 2)
    }
}

struct SearchHabitsTests {
    private let habits = SearchHabits(
        server: URL(string: "http://test")!, defaults: UserDefaults(suiteName: "habits-\(UUID().uuidString)")!)

    @Test func twoDaysMakeAHabitAndTodayDoesNotCountYet() {
        let (maya, dog) = (SearchHabit.Term.person(id: "m"), SearchHabit.Term.word("dog"))
        for day in [20_260_601, 20_260_601, 20_260_603] { habits.record([dog], photo: .init(id: "d"), day: day) }
        for day in [20_260_601, 20_260_602, 20_260_603] { habits.record([maya], photo: nil, day: day) }
        #expect(habits.summary(day: 20_260_603).often.map(\.term) == [maya])
        let next = habits.summary(day: 20_260_604)
        #expect(next.often.map(\.term) == [maya, dog])
        #expect(next.often.last?.photo?.id == "d")
        // After a month it is no habit, after two it is forgotten.
        #expect(habits.summary(day: 20_260_710) == .init(recent: [maya, dog]))
        #expect(habits.summary(day: 20_260_820) == .init())
        habits.clear()
        #expect(habits.summary(day: 20_260_604) == .init())
    }

    @Test func aSearchIsAboutItsNamesItsPlaceAndOneWord() {
        let parser = QueryParser(people: [("m", "Maya")], cities: ["Lisbon"], countries: [])
        func terms(_ text: String) -> [SearchHabit.Term] {
            let parsed = parser.parse(text)
            return SearchHabit.Term.terms(chips: parsed.chips, remainder: parsed.remainder)
        }
        #expect(terms("Maya, Lisbon 2024 dog.") == [.person(id: "m"), .city("Lisbon"), .word("dog")])
        #expect(terms("a dog on the beach") == [])
        #expect(terms("2024") == [])
    }
}

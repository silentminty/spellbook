import CoreGraphics
import Foundation
import Testing

@testable import SpellBook

private func photo(_ id: String, year: Int = 2025, month: Int = 7, city: String? = nil, isImage: Bool = true) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year, month: month, day: 2), localOffsetHours: 0,
        isImage: isImage, ratio: 1, isFavorite: false, isTrashed: false, city: city)
}

private func with(_ asset: Asset, _ people: String...) -> PersonAsset {
    PersonAsset(asset: asset, otherNamedPersonIDs: Set(people.map { "id-\($0)" }))
}

private let now = LocalClock.date(year: 2026, month: 12, day: 26)
private let people = ["Maya", "Sam", "Leo", "Ana"].map { PersonInfo(id: "id-\($0)", name: $0, assetCount: 1) }

private func start(_ assets: [Asset], removed: Set<String> = [], home: GeoPoint? = nil) -> SearchBubbles.Input {
    SearchBubbles.Input(
        assets: LibraryOrder.sorted(assets), removed: removed, people: people, home: home,
        looks: ["beach": [.init(id: "look")]], now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
}

private func selection(_ text: String) -> SearchFollowUps.Selection? {
    let parsed = QueryParser(
        people: people.map { ($0.id, $0.name) }, cities: ["Lisbon", "Porto"], countries: [], firstYear: 2023, now: now
    ).parse(text)
    return SearchFollowUps.Selection(chips: parsed.chips)
}

/// What goes with `text`, by the labels of the bubbles.
private func offered(
    _ text: String, _ assets: [Asset], photos: [PersonAsset]? = nil, of id: String = "id-Maya",
    removed: Set<String> = []
) -> [String] {
    let start = start(assets, removed: removed)
    return SearchFollowUps.make(
        .init(
            start: start, bubbles: SearchBubbles.make(start), selection: selection(text)!,
            personID: photos == nil ? nil : id, personPhotos: photos)
    ).map(\.label)
}

struct SearchFollowUpsTests {
    private let library = [
        photo("a", year: 2025, month: 7, city: "Lisbon"),
        photo("b", year: 2024, month: 7, city: "Lisbon"),
        photo("c", year: 2024, month: 10, city: "Porto"),
        photo("d", year: 2023, month: 1, city: "Madrid"),
    ]

    @Test func looksAndOtherWordsCantBeCounted() {
        #expect(selection("beach") == nil)
        #expect(selection("red car") == nil)
        #expect(selection("") == nil)
        #expect(selection("maya beach") != nil)
    }

    @Test func aCityOffersItsYearsButNoOtherCity() {
        // The people can't be counted without a person, and the looks never can: both stay.
        #expect(offered("lisbon", library) == ["Maya", "2025", "Sam", "Leo", "2024", "Ana", "Beach"])
    }

    @Test func aSeasonOffersThePlacesAndYearsThatHaveIt() {
        let labels = offered("summer", library)
        #expect(labels.contains("Lisbon") && labels.contains("2024") && labels.contains("2025"))
        #expect(!labels.contains("Porto") && !labels.contains("Madrid"))
    }

    @Test func aYearOffersNoOtherYear() {
        let labels = offered("2024", library)
        #expect(labels.contains("Lisbon") && labels.contains("Porto"))
        #expect(!labels.contains { Int($0) != nil })
    }

    @Test func aWinterOffersOnlyYearsThatBothReadingsHave() {
        // January 2023 is in the winter that began in 2022, so "winter 2023" would not find it.
        #expect(!offered("winter", library).contains("2023"))
        #expect(offered("winter", library + [photo("e", year: 2025, month: 12)]).contains("2025"))
    }

    @Test func aPersonOffersWhoWhereAndWhenOfTheirPhotos() {
        let photos = [
            with(library[3], "Ana"), with(library[1], "Sam"), with(library[0], "Sam", "Leo"),
        ]
        let labels = offered("maya", library, photos: photos)
        #expect(
            labels == ["Sam", "Lisbon", "2025", "Ana", "Madrid", "Leo", "2024", "2023", "Beach"])
        #expect(!labels.contains("Maya") && !labels.contains("Porto"))
    }

    @Test func padOffersSixPeopleFiveCitiesAndFiveYears() {
        var input = start([])
        input.amount = .pad
        input.people += ["Ben", "Ivy", "Kay", "Zoe"].map { PersonInfo(id: "id-\($0)", name: $0, assetCount: 1) }
        let photos = (0..<7).map { index in
            with(photo("a\(index)", year: 2025 - index, city: "City \(index)"), input.people[index + 1].name)
        }
        let offered = SearchFollowUps.make(
            .init(start: input, bubbles: [], selection: selection("maya")!, personID: "id-Maya", personPhotos: photos))
        #expect(offered.filter { if case .person = $0.kind { true } else { false } }.count == 6)
        #expect(offered.filter { $0.kind == .city }.count == 5)
        #expect(offered.filter { $0.kind == .year }.count == 5)
    }

    @Test func severalOfferOnlyWhatAllOfThemHave() {
        let photos = [with(library[2], "Ana"), with(library[1], "Sam"), with(library[0], "Sam", "Leo")]
        #expect(
            offered("maya sam 2025", library, photos: photos) == ["Leo", "Lisbon", "Beach"])
        // The list may be either one's.
        #expect(
            offered("sam maya 2025", library, photos: photos) == ["Leo", "Lisbon", "Beach"])
    }

    @Test func removedPhotosDontCount() {
        let labels = offered("lisbon", library, removed: ["a"])
        #expect(labels.contains("2024") && !labels.contains("2025"))
    }

    @Test func aHundredThousandPhotosTakeNoTime() {
        let start = LocalClock.date(year: 2000)
        let assets = (0..<100_000).map { number in
            Asset(
                id: "\(number)", fileCreatedAt: start.addingTimeInterval(Double(100_000 - number) * 7_000),
                localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false,
                city: number % 2 == 0 ? "Lisbon" : "Porto", latitude: 40, longitude: -8)
        }
        let input = SearchBubbles.Input(assets: assets, people: [], home: GeoPoint(lat: 0, lon: 0))
        let time = ContinuousClock().measure {
            _ = SearchFollowUps.make(.init(start: input, bubbles: [], selection: selection("summer")!))
        }
        #expect(time < .milliseconds(300))
    }
}

struct SearchYearBubbleTests {
    private func bubble(_ kind: SearchBubble.Kind, _ words: String) -> SearchBubble {
        SearchBubble(kind: kind, label: words.capitalized, words: words, size: 100)
    }

    private func phrase(_ bubble: SearchBubble, in text: String) -> String? {
        let parsed = QueryParser(people: [], cities: [], countries: [], firstYear: 2023, now: now).parse(text)
        return bubble.phrase(in: parsed.chips, remainder: parsed.remainder)
    }

    @Test func aSeasonAndAYearAreTakenOutOneByOne() {
        let summer = bubble(.season, "summer")
        let year = bubble(.year, "2025")
        #expect(phrase(summer, in: "summer 2025") == "summer")
        #expect(phrase(year, in: "summer 2025") == "2025")
        #expect(phrase(year, in: "2025") == "2025")
        // Typed "every summer", then a year tapped: "every" isn't left as a word to search for.
        #expect(phrase(summer, in: "every summer 2025") == "every summer")
        let parsed = QueryParser(people: [], cities: [], countries: [], now: now).parse("every summer 2025")
        #expect(parsed.remainder.isEmpty && parsed.chips.map(\.label) == ["Summer 2025"])
        #expect(phrase(summer, in: "last summer") == "last summer")
        #expect(phrase(year, in: "last summer") == nil)
        #expect(phrase(year, in: "2024") == nil)
    }
}

struct SearchBubbleBoardTests {
    private let space = SearchBubbleBoard.Space(width: 386, height: 330, textScale: 1)

    private func bubble(_ words: String, photo: String? = nil) -> SearchBubble {
        SearchBubble(
            kind: .city, label: words, words: words, photo: photo.map { .init(id: $0) }, size: 100)
    }

    @Test func aPadWithFewBubblesStillHasEighteenSpotsForSelections() {
        let large = SearchBubbleBoard.Space(width: 1016, height: 640, textScale: 1, amount: .pad, grow: true)
        let board = SearchBubbleBoard([bubble("one")], space: large) { _ in false }
        #expect(board.slots.count == 18)
        #expect(board.slots.compactMap(\.bubble).count == 1)
    }

    private var first: [SearchBubble] { (0..<11).map { bubble("b\($0)") } }

    private func words(_ board: SearchBubbleBoard) -> [String?] { board.slots.map { $0.bubble?.words } }

    @Test func aSelectedBubbleIsAmongTheFirstAlsoWhenItWouldNotFit() {
        let board = SearchBubbleBoard(first, space: space) { $0.words == "b10" }
        #expect(board.slots.count < 11 && !board.slots.isEmpty)
        #expect(words(board).contains("b10") && words(board).first == "b0")
    }

    @Test func thoseThatStayDontMoveAndNewOnesTakeTheFreeSpots() {
        var board = SearchBubbleBoard(first, space: space) { _ in false }
        let spots = board.slots.map(\.spot)
        let wanted = [bubble("new"), bubble("b2"), bubble("newer")]
        board.show(wanted) { $0.words == "b1" }
        #expect(board.slots.map(\.spot) == spots)
        #expect(words(board).prefix(4) == ["new", "b1", "b2", "newer"])
        #expect(words(board).dropFirst(4).allSatisfy { $0 == nil })
    }

    @Test func aSelectedNewcomerTakesTheLeastLikelySpot() {
        var board = SearchBubbleBoard(first, space: space) { _ in false }
        let kept = board.slots.compactMap(\.bubble)
        board.show(kept + [bubble("typed")]) { $0.words == "typed" }
        #expect(words(board).last == "typed")
    }

    @Test func aRemovedPhotoIsReplaced() {
        var board = SearchBubbleBoard([bubble("a", photo: "old")], space: space) { _ in false }
        board.show([bubble("a", photo: "new")]) { _ in false }
        #expect(board.slots.first?.bubble?.photo?.id == "old")
        board.show([bubble("a", photo: "new")], removed: ["old"]) { _ in false }
        #expect(board.slots.first?.bubble?.photo?.id == "new")
    }

    @Test func afterAFewFirstBubblesThereAreSpotsForMore() {
        var board = SearchBubbleBoard([bubble("a")], space: space) { _ in false }
        board.show([bubble("a"), bubble("b"), bubble("c")]) { _ in false }
        #expect(words(board).prefix(3) == ["a", "b", "c"])
    }
}

struct SearchFollowingTests {
    private let input = start([photo("a", city: "Lisbon")])

    /// Counts the requests for a person's photos.
    private final class Server {
        var asked: [String] = []
        var fails = false

        func photos(_ id: String) throws -> [PersonAsset] {
            asked.append(id)
            if fails { throw URLError(.notConnectedToInternet) }
            return [with(photo("a", city: "Lisbon"), "Sam")]
        }
    }

    private func follow(_ following: SearchFollowing, _ text: String, _ server: Server) async {
        await following.follow(selection(text), start: input, first: [], pause: .zero) { try server.photos($0) }
    }

    @Test func oneRequestForASelectedPersonAndNoneWithout() async {
        let server = Server()
        let following = SearchFollowing()
        await follow(following, "lisbon", server)
        #expect(server.asked.isEmpty)
        for text in ["maya", "maya lisbon", "maya 2025", "maya sam"] { await follow(following, text, server) }
        #expect(server.asked == ["id-Maya"])
        #expect(following.selection == selection("maya sam"))
        await follow(following, "beach", server)
        #expect(following.bubbles == nil)
    }

    @Test func withoutTheListTheFirstBubblesStay() async {
        let server = Server()
        server.fails = true
        let following = SearchFollowing()
        await follow(following, "maya", server)
        #expect(following.bubbles == nil)
    }

    @Test func aLateAnswerIsDropped() async {
        let following = SearchFollowing()
        await follow(following, "lisbon", Server())
        let before = following.bubbles
        let task = Task {
            await following.follow(selection("maya"), start: input, first: [], pause: .seconds(60)) { _ in [] }
        }
        task.cancel()
        await task.value
        #expect(following.bubbles == before)
    }
}

struct KeptSearchesTests {
    private let defaults = UserDefaults(suiteName: "kept-\(UUID().uuidString)")!
    private let server = URL(string: "http://test")!

    private func store() -> KeptSearches { KeptSearches(server: server, defaults: defaults) }

    private func photos(_ ids: String...) -> [SearchBubble.Photo] { ids.map { .init(id: $0) } }

    @Test func keptNewestFirstAndASecondTapLetsGo() {
        let kept = store()
        kept.toggle("maya  lisbon", mode: .smart, photos: photos("1", "2", "3", "4"))
        kept.toggle("receipt", mode: .ocr, photos: [])
        #expect(kept.all.map(\.words) == ["receipt", "maya lisbon"])
        #expect(kept.all.last?.photos == photos("1", "2", "3"))
        #expect(kept.isKept("Maya Lisbon ", mode: .smart))
        #expect(!kept.isKept("maya lisbon", mode: .filename))
        #expect(store().all == kept.all)
        kept.toggle("Maya Lisbon", mode: .smart, photos: [])
        #expect(store().all.map(\.words) == ["receipt"])
    }

    @Test func twelveAtMost() {
        let kept = store()
        for number in 1...13 { kept.toggle("search \(number)", mode: .smart, photos: []) }
        #expect(kept.all.count == 12)
        #expect(kept.all.first?.words == "search 13" && kept.all.last?.words == "search 2")
    }

    @Test func aRunBringsTheNewPhotos() {
        let kept = store()
        kept.toggle("beach", mode: .smart, photos: [])
        kept.found("beach", mode: .smart, photos: photos("new"))
        kept.found("snow", mode: .smart, photos: photos("other"))
        #expect(store().all.map(\.photos) == [photos("new")])
    }

    @Test func nothingIsKeptForNoWords() {
        let kept = store()
        kept.toggle("  ", mode: .smart, photos: [])
        #expect(kept.all.isEmpty)
    }
}

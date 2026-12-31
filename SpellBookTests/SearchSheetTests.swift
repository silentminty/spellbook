import CoreGraphics
import Testing
@testable import SpellBook

/// Where Search's sheet comes to rest, and what its titles and chips say.
struct SearchSheetTests {
    @Test func columnsLeaveRoomForTwoRowsBesideTheFirstPhoto() {
        let compact = SearchPhotoGrid(width: 361, regular: false)
        #expect(compact.columns == 3 && compact.beside == 2 && compact.side == 116)
        #expect(SearchPhotoGrid(width: 1000, regular: false).columns == 3)
        for (width, columns) in [(617, 3), (618, 4), (680, 4), (774, 5), (802, 5), (1000, 6), (1344, 8)] {
            let grid = SearchPhotoGrid(width: CGFloat(width), regular: true)
            #expect(grid.columns == columns)
            #expect(grid.side >= 150)
            #expect(grid.beside == (columns - 2) * 2)
            #expect(grid.topCount + 3 == columns * 2)
        }
    }

    private let full: CGFloat = 420

    private func settle(
        _ released: CGFloat, to target: CGFloat, velocity: CGFloat = 0, from start: CGFloat = 0
    ) -> CGFloat {
        SearchSheet.settle(start: start, released: released, target: target, velocity: velocity, full: full)
    }

    @Test func aSlowDragRestsAtTheNearerEnd() {
        #expect(settle(150, to: 150) == 0)
        #expect(settle(260, to: 260) == full)
    }

    @Test func aFlickGoesItsWayFromAnywhere() {
        #expect(settle(60, to: 200, velocity: 1) == full)
        #expect(settle(380, to: 200, velocity: -1) == 0)
    }

    @Test func aFlickFromTheSheetStopsAtTheTopOfThePhotos() {
        #expect(settle(100, to: 900, velocity: 3) == full)
    }

    @Test func photosTheFingerReachedGlideOn() {
        #expect(settle(600, to: 900, velocity: 3) == 900)
    }

    @Test func aFlickBackFromDeepStopsAtTheTopOfThePhotos() {
        #expect(settle(1500, to: 80, velocity: -4, from: 1800) == full)
        // Also when the finger went on past their top.
        #expect(settle(300, to: -200, velocity: -4, from: 760) == full)
        #expect(settle(200, to: 200, from: 760) == full)
    }

    @Test func draggingDownFromTheTopBringsTheBubblesBack() {
        #expect(settle(full - 60, to: -200, velocity: -2, from: full) == 0)
        #expect(settle(100, to: 100) == 0)
    }

    @Test func theSheetCoversTheLowerPartOfTheScreen() {
        var sheet = SearchSheet(page: 756, topInset: 62, bottomInset: 34, header: 110, width: 393)
        // The sheet's top, in the screen's points.
        #expect(abs((sheet.topInset + sheet.header + sheet.bubbles) - 852 * 0.6) < 0.5)
        #expect(sheet.full == sheet.bubbles + sheet.title)
        #expect(sheet.isMeasured)
        sheet.header = 0
        #expect(!sheet.isMeasured)
    }

    private func selections(_ text: String) -> [SearchSelection] {
        let parsed = QueryParser(
            people: [(id: "id-Maya", name: "Maya"), (id: "id-Sam", name: "Sam")], cities: ["Lisbon"], countries: [],
            firstYear: 2023, now: LocalClock.date(year: 2026, month: 12, day: 26)
        ).parse(text)
        return SearchSelection.read(text, chips: parsed.chips, remainder: parsed.remainder)
    }

    @Test func theFirstSaidIsTheTitleAndTheRestFollow() {
        let found = selections("maya lisbon summer")
        #expect(found.map(\.name) == ["Maya", "Lisbon", "Summer"])
        #expect(SearchSelection.subtitle(found, mode: nil) == "in Lisbon, summer")
        #expect(SearchSelection.subtitle(selections("lisbon maya"), mode: nil) == "with Maya")
        #expect(SearchSelection.subtitle(selections("maya sam"), mode: nil) == "with Sam")
    }

    @Test func looksAreNamedOneByOne() {
        let found = selections("maya beach night")
        #expect(found.map(\.name) == ["Maya", "Beach", "Night"])
        #expect(found.map(\.kind) == [.person(id: "id-Maya"), .look, .look])
    }

    @Test func otherWordsAreNamedTogether() {
        let found = selections("red car in maya photos")
        #expect(found.map(\.name) == ["red car in", "Maya", "Photos"])
        #expect(found[0].kind == .text)
    }

    @Test func oneThingAloneSaysHowThePhotosAreOrdered() {
        #expect(SearchSelection.subtitle(selections("maya"), mode: nil) == "Newest first")
        #expect(SearchSelection.subtitle(selections("beach"), mode: nil) == "Ranked by meaning")
        #expect(SearchSelection.subtitle(selections("maya"), mode: "Filename") == "Searching filename")
    }

    @Test func aChipsCrossTakesItsWordsOut() {
        let model = SearchModel(
            source: SearchSource(
                smart: { _ in throw CancellationError() }, metadata: { _ in throw CancellationError() },
                people: { _ in [] },
                parser: {
                    QueryParser(people: [(id: "id-Maya", name: "Maya")], cities: ["Lisbon"], countries: [])
                },
                remember: { _ in }),
            typingPause: .seconds(60))
        func remove(_ name: String) {
            let found = SearchSelection.read(model.text, chips: model.chips, remainder: model.remainder)
            if let selection = found.first(where: { $0.name == name }) { model.remove(selection) }
        }
        model.text = "red maya car lisbon"
        remove("red car")
        #expect(model.text == "maya lisbon")
        remove("Maya")
        #expect(model.text == "lisbon")
        remove("Lisbon")
        #expect(model.text == "")
        #expect(!model.hasQuery)
    }
}

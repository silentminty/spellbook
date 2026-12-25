import CoreGraphics
import Testing

@testable import immich_native

private func shot(_ id: String, year: Int, favorite: Bool = false) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year, month: 12, day: 25), localOffsetHours: 0, isImage: true,
        ratio: 1, isFavorite: favorite, isTrashed: false)
}

struct YearsCorridorCoverTests {
    private let assets = [shot("new", year: 2020), shot("liked", year: 2020, favorite: true), shot("old", year: 2020)]

    private func cover(photo: String? = nil, shown: String? = nil, tile: String? = nil) -> String? {
        YearsCorridor.cover(of: assets, photo: photo, shown: shown, tile: tile, people: nil)?.id
    }

    @Test func withoutAnythingElseItIsTheYearsCover() {
        #expect(cover() == "liked")
    }

    @Test func thePhotoFromTheTileHangsAsItWasThere() {
        #expect(cover(tile: "old") == "old")
    }

    @Test func thePhotoYouLookAtIsNotSwapped() {
        #expect(cover(shown: "new", tile: "old") == "new")
    }

    @Test func thePhotoThePageWasOpenedFromKeepsItsPlace() {
        #expect(cover(photo: "old", shown: "new") == "old")
    }

    @Test func aDeletedPhotoGivesWayToTheNext() {
        #expect(cover(photo: "gone", shown: "gone too", tile: "old") == "old")
        #expect(cover(photo: "gone") == "liked")
    }
}

@MainActor
struct YearsAgoTodayTileTests {
    private let tile = YearsAgoTodayTile()

    init() {
        tile.dayKey = 20261225
        tile.groups = [
            Spells.YearGroup(year: 2025, assets: [shot("a", year: 2025)]),
            Spells.YearGroup(year: 2019, assets: [shot("b", year: 2019), shot("c", year: 2019)]),
        ]
    }

    @Test func itShowsTheYearAndPhotoItIsGiven() {
        #expect(tile.show(year: 2019, assetID: "c", dayKey: 20261225))
        #expect(tile.frontYear == 2019)
        #expect(tile.pinned == [2019: "c"])
        #expect(tile.motion.position == 1)
    }

    @Test(arguments: [(2018, "b", 20261225), (2019, "gone", 20261225), (2019, "b", 20261226)])
    func itStaysAsItIsForWhatItDoesNotHave(year: Int, asset: String, day: Int) {
        #expect(!tile.show(year: year, assetID: asset, dayKey: day))
        #expect(tile.frontYear == nil)
        #expect(tile.pinned.isEmpty)
    }

    @Test func anotherDayForgetsThePhotos() {
        tile.show(year: 2019, assetID: "c", dayKey: 20261225)
        tile.reset()
        #expect(tile.frontYear == nil && tile.pinned.isEmpty && tile.motion.position == 0)
    }

    @Test func theFlightNeedsAQuarterOfTheTileOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 390, height: 844)
        #expect(YearsAgoFlight.isOnScreen(CGRect(x: 16, y: 500, width: 358, height: 204), in: screen))
        #expect(YearsAgoFlight.isOnScreen(CGRect(x: 16, y: 780, width: 358, height: 204), in: screen))
        #expect(!YearsAgoFlight.isOnScreen(CGRect(x: 16, y: 800, width: 358, height: 204), in: screen))
        #expect(!YearsAgoFlight.isOnScreen(CGRect(x: 16, y: -300, width: 358, height: 204), in: screen))
        #expect(!YearsAgoFlight.isOnScreen(.zero, in: screen))
    }
}

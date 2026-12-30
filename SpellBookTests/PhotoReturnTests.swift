import SwiftUI
import Testing
@testable import SpellBook

@MainActor
struct PhotoReturnTests {
    private let photos = (0..<3).map { number in
        Asset(
            id: "\(number)", fileCreatedAt: LocalClock.date(year: 2026, month: 12, day: 20 - number),
            localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }
    private let palette = PhotoSpell(spell: .colorOfYear, line: "Your 2026", opening: .palette(year: 2026))
    private let wideWorld = PhotoSpell(spell: .wideWorld, line: "Look around", opening: .wideWorld(assetID: "1"))
    private let byHeart = PhotoSpell(spell: .silver, line: "1 favorite", opening: .byHeart(assetID: "1"))

    /// A router with the second photo open, and then `spell` opened from it.
    private func opened(_ spell: PhotoSpell, over path: [Route] = []) throws -> Router {
        let router = Router()
        router.paths[.home] = path
        router.openViewer(photos, at: 1)
        router.openPages(spell.opening.routes, from: try #require(router.viewer))
        return router
    }

    private func leadsToPhoto(_ router: Router) -> Bool {
        router.leadsToPhoto(from: router.paths[router.section, default: []], in: router.section)
    }

    @Test func theSpellReplacesThePhotoPageAndBackBringsItAgain() throws {
        let router = try opened(palette, over: [.trips])
        #expect(router.viewer == nil)
        #expect(router.paths[.home] == [.trips, .palette(year: 2026)])
        #expect(leadsToPhoto(router))

        router.returnToPhoto(without: [])
        #expect(router.viewer?.index == 1 && router.viewer?.photos.count == 3)
        #expect(router.viewer?.underneath == Route.trips.backTarget)
        #expect(router.paths[.home] == [.trips])
        #expect(router.photoReturn == nil)
    }

    @Test func wideWorldGoesBackInOneStep() throws {
        let router = try opened(wideWorld)
        #expect(router.paths[.home] == [.wideWorldPlaces(current: "1"), .wideWorld(assetID: "1")])
        router.returnToPhoto(without: [])
        #expect(router.viewer != nil && router.paths[.home] == [])
    }

    @Test func searchComesBackUnderThePhoto() throws {
        let router = Router()
        router.openSearch()
        router.searchPath = [.settings]
        router.openViewer(photos, at: 1)
        router.openPages(palette.opening.routes, from: try #require(router.searchViewer))
        #expect(!router.showSearch && router.searchViewer == nil)
        #expect(router.paths[.home] == [.palette(year: 2026)])
        #expect(leadsToPhoto(router))

        router.returnToPhoto(without: [])
        #expect(router.showSearch && router.searchPath == [.settings] && router.paths[.home] == [])
        #expect(!router.isPhotoPageClosed)
        router.openPhotoOverSearch()
        #expect(router.searchViewer?.index == 1 && router.viewer == nil)
    }

    @Test func goingAnywhereElseForgetsThePhoto() throws {
        let leave: [(Router) -> Void] = [
            { $0.push(.settings) }, { $0.go(.home) }, { $0.go(.people) }, { $0.pop(in: .home) }, { $0.openSearch() },
        ]
        for step in leave {
            let router = try opened(palette)
            step(router)
            #expect(router.photoReturn == nil)
        }
    }

    @Test func allPhotosFromTheSpellLeadsBackOneStepAtATime() throws {
        let router = try opened(wideWorld)
        router.openAllPhotos(at: photos[2])
        #expect(!leadsToPhoto(router))
        router.pop(in: .home)
        #expect(leadsToPhoto(router))
        router.returnToPhoto(without: [])
        #expect(router.viewer?.index == 1 && router.paths[.home] == [])
    }

    @Test func allPhotosLeadsBackToThePhoto() throws {
        let router = Router()
        router.paths[.home] = [.trips]
        router.openViewer(photos, at: 1)
        router.openAllPhotos(at: photos[1], from: try #require(router.viewer))
        #expect(router.viewer == nil && router.paths[.home] == [.trips, .allPhotos])
        #expect(router.allPhotosAsset?.id == "1" && leadsToPhoto(router))

        // Another photo opened there and closed again changes nothing.
        router.openViewer([photos[2]], at: 0)
        #expect(router.viewer?.isOverAllPhotos == true)
        router.viewer = nil
        #expect(leadsToPhoto(router))

        router.returnToPhoto(without: [])
        #expect(router.viewer?.index == 1 && router.viewer?.underneath == Route.trips.backTarget)
        #expect(router.paths[.home] == [.trips] && router.photoReturn == nil)
    }

    @Test(arguments: [[], [Route.allPhotos]]) func allPhotosFromSearchLeadsBackToThePhotoAndSearch(under: [Route])
        throws
    {
        let router = Router()
        router.paths[.home] = under
        router.openSearch()
        router.openViewer(photos, at: 1)
        router.openAllPhotos(at: photos[1], from: try #require(router.searchViewer))
        // The page is there once, also when it was in front under search.
        #expect(!router.showSearch && router.paths[.home] == [.allPhotos])
        #expect(router.allPhotosAsset?.id == "1" && leadsToPhoto(router))

        router.returnToPhoto(without: [])
        #expect(router.showSearch && router.paths[.home] == under)
        router.openPhotoOverSearch()
        #expect(router.searchViewer?.index == 1)
    }

    @Test func anotherPageOfTheSameSpellKeepsThePhoto() throws {
        let trip = PhotoSpell(spell: .lastTrip, line: "A trip", opening: .trip(UUID()))
        let router = try opened(trip)
        router.push(.trips)
        // Its own back leads to the trip, and only there does back lead to the photo.
        #expect(router.photoReturn != nil && !leadsToPhoto(router))
        router.pop(in: .home)
        #expect(leadsToPhoto(router))
    }

    @Test func aPhotoOpenedFromTheSpellAndClosedKeepsTheFirstOne() throws {
        let router = try opened(palette)
        router.openViewer([photos[2]], at: 0)
        router.viewer = nil
        #expect(leadsToPhoto(router))

        // Also when that photo led to a spell and back.
        router.openViewer([photos[2]], at: 0)
        router.openPages(byHeart.opening.routes, from: try #require(router.viewer))
        #expect(router.paths[.home] == [.palette(year: 2026), .byHeart(opening: .photo("1"))])
        router.returnToPhoto(without: [])
        #expect(router.viewer?.photos.count == 1)
        router.viewer = nil
        router.returnToPhoto(without: [])
        #expect(router.viewer?.photos.count == 3 && router.paths[.home] == [])
    }

    @Test func aDeletedPhotoLeadsToItsNeighborOrToThePageUnderneath() throws {
        let router = try opened(palette)
        router.returnToPhoto(without: ["1"])
        #expect(router.viewer?.photos[safe: router.viewer?.index ?? -1]?.id == "2")

        let empty = try opened(palette, over: [.trips])
        empty.returnToPhoto(without: ["0", "1", "2"])
        #expect(empty.isPhotoPageClosed && empty.paths[.home] == [.trips] && empty.photoReturn == nil)
    }
}

@MainActor
struct PhotoPageSpellsTests {
    private struct TimedOut: Error {}

    private func until(_ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < limit else { throw TimedOut() }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private let atlas = PhotoSpell(
        spell: .passport, line: "Vík",
        opening: .atlas(AtlasSpot(assetID: "a", place: GeoPoint(lat: 63, lon: -19), hasTown: true)))
    private let palette = PhotoSpell(spell: .colorOfYear, line: "Your 2026", opening: .palette(year: 2026))
    private let people = PhotoSpell(
        spell: .peopleOverTime, line: "Maya", opening: .person(id: "m", year: 2026, month: 4))

    private func found(_ id: String, _ spells: [PhotoSpell], people: Bool = true) -> PhotoPageSpells.Found {
        .init(photoID: id, spells: spells, knowsPeople: people)
    }

    @Test func theyOnlyComeOutWhenOneFits() {
        let spells = PhotoPageSpells()
        spells.take(found("a", []))
        spells.bringOut()
        #expect(!spells.isOut)
        spells.take(found("b", [palette]))
        spells.bringOut()
        #expect(spells.isOut)
        // Swiping to a photo without any puts them away.
        spells.take(found("c", []))
        #expect(!spells.isOut && spells.shown.isEmpty)
    }

    @Test func theyOnlySpringOutForTheStar() {
        let spells = PhotoPageSpells()
        spells.take(found("a", [palette]))
        spells.bringOut()
        #expect(spells.comeOut)
        // Back from a spell they are out already.
        spells.stayOut()
        #expect(spells.isOut && !spells.comeOut)
        spells.putAway()
        spells.bringOut()
        #expect(spells.comeOut)
    }

    @Test func theNextPhotoWaitsAMomentForNames() async throws {
        let spells = PhotoPageSpells(patience: .milliseconds(20))
        spells.take(found("a", [atlas, palette], people: false))
        #expect(spells.photoID == "a")
        spells.bringOut()
        spells.take(found("b", [palette], people: false))
        #expect(spells.photoID == "a")
        try await until { spells.photoID == "b" }
        #expect(spells.shown == [palette])
        // Names that are there in time come with the rest.
        spells.take(found("c", [palette], people: false))
        spells.take(found("c", [people, palette]))
        #expect(spells.photoID == "c" && spells.shown == [people, palette] && spells.beforeLateOne == nil)
    }

    @Test func aLateSpellLeavesTheOldPlacesInForceForAMoment() async throws {
        let spells = PhotoPageSpells(settlingTime: .milliseconds(20))
        spells.take(found("a", [atlas, palette]))
        spells.bringOut()
        spells.take(found("a", [people, atlas, palette]))
        #expect(spells.shown.count == 3 && spells.beforeLateOne == [atlas, palette])
        try await until { spells.beforeLateOne == nil }
    }
}

struct PhotoSpellsLayoutTests {
    private let room = ViewerRoom(
        size: CGSize(width: 402, height: 874), insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
        headerHeight: 70)

    @Test(arguments: 1...5) func theArcIsCenteredAndLowestInTheMiddle(_ count: Int) throws {
        let area = PhotoSpellsLayout(room: room, largeText: false).spells
        let places = PhotoSpellsLayout.arc(count, in: area.size)
        #expect(places.count == count)
        #expect(abs((places[0].x + places[count - 1].x) / 2 - area.width / 2) < 0.001)
        #expect(places[0].y == places[count - 1].y)
        #expect(places.map(\.y).max() == places[count / 2].y)
        for (left, right) in zip(places, places.dropFirst()) {
            #expect(abs(right.x - left.x - PhotoSpellsLayout.step(in: area.width)) < 0.001)
        }
        #expect(places[0].x - PhotoSpellsLayout.orb / 2 >= 0 && places[0].y >= 0)
    }

    @Test func thePhotoStaysAboveItsSpells() {
        let full = room.photoRegion(video: false)
        for largeText in [false, true] {
            let layout = PhotoSpellsLayout(room: room, largeText: largeText)
            #expect(layout.kind == (largeText ? .list : .arc))
            #expect(layout.photo.minY == full.minY && layout.photo.maxY < layout.spells.minY)
            #expect(layout.spells.maxY <= room.size.height - room.bottomControls)
        }
    }

    @Test func onItsSideTheSpellsStandBesideThePhoto() {
        let side = ViewerRoom(
            size: CGSize(width: 874, height: 402), insets: EdgeInsets(top: 0, leading: 62, bottom: 20, trailing: 62),
            headerHeight: 70)
        let layout = PhotoSpellsLayout(room: side, largeText: false)
        #expect(layout.kind == .column)
        #expect(layout.photo.maxX < layout.spells.minX && layout.spells.maxX <= 874 - 62)
    }

    @Test func aTapFindsTheSpellAtItsPlace() {
        let spells = [
            PhotoSpell(spell: .silver, line: "", opening: .byHeart(assetID: "a")),
            PhotoSpell(spell: .colorOfYear, line: "", opening: .palette(year: 2026)),
        ]
        let area = CGSize(width: 378, height: 200)
        let places = PhotoSpellsLayout.arc(2, in: area)
        for (place, spell) in zip(places, spells) {
            #expect(PhotoSpellsLayout.spell(at: CGPoint(x: place.x, y: place.y + 30), in: spells, area: area) == spell)
        }
        #expect(PhotoSpellsLayout.spell(at: CGPoint(x: 5, y: 60), in: spells, area: area) == nil)
    }
}

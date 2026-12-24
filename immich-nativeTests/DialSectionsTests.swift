import Testing
@testable import immich_native

@MainActor
struct DialSectionsTests {
    @Test func fullLibraryShowsThreeSectionsInDialOrder() {
        #expect(DialSections.visible(peopleLoaded: true, namedPeopleCount: 3) == [.allPhotos, .home, .people])
    }

    @Test func peopleLeavesWhenLoadedWithNoNamedPeople() {
        #expect(DialSections.visible(peopleLoaded: true, namedPeopleCount: 0) == [.allPhotos, .home])
        #expect(DialSections.visible(peopleLoaded: false, namedPeopleCount: 0) == [.allPhotos, .home, .people])
        #expect(DialSections.resolved(current: .people, visible: [.allPhotos, .home]) == .home)
    }

    @Test func removedOrUnsupportedRestoredSectionFallsBackToHome() {
        #expect(AppSection.restored("places") == .home)
        #expect(AppSection.restored("unknown") == .home)
        #expect(AppSection.restored("allPhotos") == .allPhotos)
        #expect(AppSection.restored("atlas") == .atlas)
        #expect(AppSection.restored("atlas", in: AppSection.phoneBar) == .home)
    }

    @Test func neighborStopsAtEnds() {
        let v = AppSection.phoneBar
        #expect(DialSections.neighbor(of: .home, offset: 1, in: v) == .people)
        #expect(DialSections.neighbor(of: .home, offset: -1, in: v) == .allPhotos)
        #expect(DialSections.neighbor(of: .allPhotos, offset: -1, in: v) == nil)
        #expect(DialSections.neighbor(of: .people, offset: 1, in: v) == nil)
    }

    @Test func atlasTakesItsSidebarSpotOnlyWithLocatedAssets() {
        let video = Asset(id: "video", fileCreatedAt: LocalClock.date(year: 2025), localOffsetHours: 0,
                          isImage: false, ratio: 1, isFavorite: false, isTrashed: false, latitude: 40, longitude: -100)
        var trashed = video
        trashed.isTrashed = true
        let visible = SidebarSections.visible(showsPeople: true, showsAtlas: Atlas.availability(assets: [video]).isAvailable,
                                              showsEchoes: true)
        let empty = SidebarSections.visible(showsPeople: true, showsAtlas: Atlas.availability(assets: [trashed]).isAvailable,
                                            showsEchoes: true)
        // Echoes is put away, so it stays out even with enough sounds.
        #expect(visible == [.home, .allPhotos, .people, .atlas, .search])
        #expect(empty == [.home, .allPhotos, .people, .search])
    }

    @Test func sidebarListsFiveRecentTripsAndOpensTheChosenTrip() throws {
        let trips = (1...7).map { day in SavedTrip(name: "Trip \(day)", startDay: 20250100 + day, endDay: 20250100 + day) }
        let recent = SidebarSections.recentTrips(trips)
        #expect(recent.map(\.startDay) == [20250107, 20250106, 20250105, 20250104, 20250103])
        let first = try #require(recent.first)
        let last = try #require(recent.last)
        let router = Router()
        router.go(.atlas)
        router.openSidebarTrip(first.id)
        #expect(router.paths[.atlas] == [.lastTrip(tripID: first.id)])
        router.openSidebarTrip(last.id)
        #expect(router.paths[.atlas] == [.lastTrip(tripID: last.id)])
        #expect(BackTarget.below(path: router.paths[.atlas, default: []], root: .atlas) == Route.atlas.backTarget)
    }
}

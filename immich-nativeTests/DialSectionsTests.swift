import Testing
@testable import immich_native

@MainActor
struct DialSectionsTests {
    private func visible(peopleLoaded: Bool = true, named: Int = 3, libraryLoaded: Bool = true, geotagged: Int = 10) -> [AppSection] {
        DialSections.visible(peopleLoaded: peopleLoaded, namedPeopleCount: named, libraryLoaded: libraryLoaded, geotaggedCount: geotagged)
    }

    @Test func fullLibraryShowsAllFourInDialOrder() {
        #expect(visible() == [.allPhotos, .home, .people, .places])
    }

    @Test func peopleLeavesWhenLoadedWithNoNamedPeople() {
        #expect(visible(named: 0) == [.allPhotos, .home, .places])
    }

    @Test func placesLeavesWhenLibraryLoadedWithoutGPS() {
        #expect(visible(geotagged: 0) == [.allPhotos, .home, .people])
    }

    @Test func nothingLeavesBeforeStoresLoad() {
        #expect(visible(peopleLoaded: false, named: 0, libraryLoaded: false, geotagged: 0) == [.allPhotos, .home, .people, .places])
    }

    @Test func bothCanLeaveTogether() {
        #expect(visible(named: 0, geotagged: 0) == [.allPhotos, .home])
    }

    @Test func removedCurrentSectionFallsBackToHome() {
        let v: [AppSection] = [.allPhotos, .home, .places]
        #expect(DialSections.resolved(current: .people, visible: v) == .home)
        #expect(DialSections.resolved(current: .places, visible: v) == .places)
        #expect(DialSections.resolved(current: .trash, visible: v) == .trash)
    }

    @Test func neighborStopsAtEnds() {
        let v: [AppSection] = [.allPhotos, .home, .places]
        #expect(DialSections.neighbor(of: .home, offset: 1, in: v) == .places)
        #expect(DialSections.neighbor(of: .home, offset: -1, in: v) == .allPhotos)
        #expect(DialSections.neighbor(of: .allPhotos, offset: -1, in: v) == nil)
        #expect(DialSections.neighbor(of: .places, offset: 1, in: v) == nil)
        #expect(DialSections.neighbor(of: .people, offset: 1, in: v) == nil)
    }
}

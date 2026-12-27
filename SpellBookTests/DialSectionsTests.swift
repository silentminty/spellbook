import Testing
@testable import SpellBook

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
        #expect(AppSection.restored("atlas") == .home)
    }

    @Test func neighborStopsAtEnds() {
        let v = AppSection.phoneBar
        #expect(DialSections.neighbor(of: .home, offset: 1, in: v) == .people)
        #expect(DialSections.neighbor(of: .home, offset: -1, in: v) == .allPhotos)
        #expect(DialSections.neighbor(of: .allPhotos, offset: -1, in: v) == nil)
        #expect(DialSections.neighbor(of: .people, offset: 1, in: v) == nil)
    }

    @Test func wideningKeepsTheSectionUnderItsPushedPages() {
        #expect(AppSection.allPhotos.homePath(above: []) == [.allPhotos])
        #expect(AppSection.people.homePath(above: []) == [.people(nil)])
        #expect(AppSection.people.homePath(above: [.settings]) == [.people(nil), .settings])
        #expect(AppSection.allPhotos.homePath(above: [.atlas]) == [.allPhotos, .atlas])
        #expect(AppSection.home.homePath(above: [.trash]) == [.trash])
    }

    @Test func resizingKeepsOneWayBackToHome() {
        let router = Router()
        router.go(.allPhotos)
        router.push(.people("sam"))
        router.useHomeStack()
        #expect(router.section == .home)
        #expect(router.paths[.allPhotos] == nil)
        router.useHomeStack()
        #expect(router.paths[.home] == [.allPhotos, .people("sam")])
        router.pop(in: .home)
        router.pop(in: .home)
        #expect(router.showsRoot(of: .home))
    }
}

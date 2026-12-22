import Testing
@testable import immich_native

@MainActor
struct BackTargetTests {
    @Test func backOrbShowsThePageUnderneath() {
        let yearsAgo = Route.yearsAgoToday(dayKey: 1221, initialYear: nil)
        // All photos from the Timeline orb goes back to Years ago today, wearing the spell's emblem.
        #expect(BackTarget.below(path: [yearsAgo, .allPhotos], root: .home)
                == BackTarget(icon: SpellLore.emblem(.yearsAgoToday), title: "Years ago today"))
        // Years ago today sits right on Home: the house.
        #expect(BackTarget.below(path: [yearsAgo], root: .home) == BackTarget(icon: "house", title: "Home"))
        #expect(BackTarget.below(path: [], root: .home) == BackTarget(icon: "house", title: "Home"))
    }

    @Test func popGoesBackOnePageInThatSectionOnly() {
        let router = Router()
        router.paths[.home] = [.yearsAgoToday(dayKey: 1221, initialYear: 2019), .allPhotos]
        router.paths[.people] = [.settings]
        router.pop(in: .home)
        #expect(router.paths[.home] == [.yearsAgoToday(dayKey: 1221, initialYear: 2019)])
        #expect(router.paths[.people] == [.settings])
        router.pop(in: .home)
        router.pop(in: .home)
        #expect(router.paths[.home] == [])
    }
}

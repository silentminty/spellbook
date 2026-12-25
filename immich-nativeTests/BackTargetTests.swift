import Testing
import SwiftUI
@testable import immich_native

@MainActor
struct BackTargetTests {
    @Test func backOrbShowsThePageUnderneath() {
        let yearsAgo = Route.yearsAgoToday(dayKey: 1221, initialYear: nil)
        // All photos from the Timeline orb goes back to Years ago today, wearing the spell's emblem.
        #expect(
            BackTarget.below(path: [yearsAgo, .allPhotos], root: .home)
                == BackTarget(icon: SpellLore.emblem(.yearsAgoToday), title: "Years ago today"))
        // Years ago today sits right on Home: the house.
        #expect(BackTarget.below(path: [yearsAgo], root: .home) == BackTarget(icon: "house", title: "Home"))
        #expect(BackTarget.below(path: [], root: .home) == BackTarget(icon: "house", title: "Home"))
    }

    @Test func theDaysPhotosGoBackToTheCorridor() {
        let corridor = Route.yearsAgoToday(dayKey: 1221, initialYear: nil)
        let day = Route.yearsAgoTodayDay(dayKey: 1221, year: 2019)
        let emblem = BackTarget(icon: SpellLore.emblem(.yearsAgoToday), title: "Years ago today")
        #expect(BackTarget.below(path: [corridor, day], root: .home) == emblem)
        // All photos opened from there returns to the day's photos, under the same name.
        #expect(BackTarget.below(path: [corridor, day, .allPhotos], root: .home) == emblem)
        #expect(day.spell == .yearsAgoToday)
    }

    @Test func allFavoritesGoesBackToByHeartAndNamesItselfForWhatOpensOverIt() {
        let byHeart = Route.byHeart()
        #expect(
            BackTarget.below(path: [byHeart, .allFavorites], root: .home)
                == BackTarget(icon: SpellLore.emblem(.silver), title: "By heart"))
        #expect(
            BackTarget.below(path: [byHeart, .allFavorites, .allPhotos], root: .home)
                == BackTarget(icon: "square.grid.2x2", title: "All favorites"))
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

    @Test(arguments: [Route.yearsAgoToday(dayKey: 1221, initialYear: 2019), .palette(year: 2024)])
    func selectingHomeClearsAllPhotosOpenedFromASpell(_ spell: Route) {
        let router = Router()
        router.push(spell)
        router.push(.allPhotos)
        router.go(.allPhotos)
        router.push(.settings)

        router.go(.home)

        #expect(router.section == .home)
        #expect(router.path(.home).wrappedValue.isEmpty)
        #expect(router.paths[.allPhotos] == [.settings])
    }

    @Test func palettePushesAllPhotosAtTheRequestedMonth() {
        let router = Router()
        let palette = Route.palette(year: 2024)
        router.push(palette)
        router.allPhotosDay = LocalClock.date(year: 2026, month: 7, day: 14)
        let month = LocalClock.date(year: 2024, month: 2)

        router.openAllPhotos(inMonth: month)

        let path = router.paths[.home] ?? []
        #expect(router.section == .home)
        #expect(path == [palette, .allPhotos])
        #expect(router.allPhotosMonth == month)
        #expect(router.allPhotosDay == nil)
        #expect(
            BackTarget.below(path: path, root: .home)
                == BackTarget(icon: SpellLore.emblem(.colorOfYear), title: "Palette"))
        router.pop(in: .home)
        #expect(router.paths[.home] == [palette])
        #expect(BackTarget.below(path: [palette], root: .home) == BackTarget(icon: "house", title: "Home"))
    }

    @Test func everyWideWorldPhotoLeadsBackToTheList() {
        // And the list leads Home.
        let list = Route.wideWorldPlaces(current: "a")
        #expect(BackTarget.below(path: [list, .wideWorld(assetID: "b")], root: .home).title == "All places")
        #expect(BackTarget.below(path: [list], root: .home).title == AppSection.home.title)
    }
}

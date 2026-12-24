import Foundation
import Testing
@testable import immich_native

struct SpellCasterTests {
    @Test func onlyTheThreeActionlessStandInsDontCast() {
        let silent: Set<SpellID> = [.wideWorld, .goldenHour, .whereItBegan]
        for spell in SpellID.allCases {
            #expect(SpellCaster.casts(spell) == !silent.contains(spell), "\(spell)")
        }
    }

    @Test @MainActor func livePortraitsOpensOnHomeWithOrWithoutAPortrait() {
        let router = Router()
        SpellCaster.openLivePortraits(router: router)
        SpellCaster.openLivePortraits(assetID: "today", router: router)

        #expect(router.paths[.home] == [.livePortraits(assetId: nil), .livePortraits(assetId: "today")])
        #expect(router.viewer == nil)
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.livePortraits), title: "Live portraits"))
    }

    @Test func everyRealSpellAndTheTwoWiredStandInsCast() {
        for spell: SpellID in [.yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport, .impossibleDay] {
            #expect(SpellCaster.casts(spell))
        }
    }

    @Test @MainActor func byHeartOpensOnHomeOnceAndItsBackOrbNamesIt() {
        let router = Router()
        SpellCaster.openByHeart(router: router)
        SpellCaster.openByHeart(router: router)
        #expect(router.paths[.home] == [.byHeart(opening: .arrival)])
        router.openAllPhotos(on: Date())
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: "heart.fill", title: "By heart"))
        #expect(Route.byHeart() == Route.byHeart(opening: .arrival))
        #expect(Route.byHeart(opening: .standingStill) != Route.byHeart())
    }

    @Test @MainActor func atlasOpensOnHomeAndAllPhotosReturnsToAtlas() {
        let router = Router()
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        #expect(router.section == .home)
        #expect(router.paths[.home] == [.atlas])
        let day = LocalClock.date(year: 2024, month: 3, day: 18)
        router.openAllPhotos(on: day)
        #expect(router.paths[.home] == [.atlas, .allPhotos])
        #expect(router.allPhotosDay == day)
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.passport), title: "Atlas"))
    }

    @Test @MainActor func atlasCarriesTheTilePlaceUntilItsHomeRouteIsPopped() {
        let router = Router()
        let point = GeoPoint(lat: -33, lon: 151)
        SpellCaster.openAtlas(at: point, router: router)
        SpellCaster.openAtlas(router: router)
        #expect(router.paths[.home] == [.atlas])
        #expect(router.showsAtlas && router.atlasTilePlace == point)
        router.openAllPhotos(on: Date())
        #expect(router.atlasTilePlace == point)
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.passport), title: "Atlas"))
        router.pop(in: .home)
        router.pop(in: .home)
        #expect(!router.showsAtlas && router.atlasTilePlace == nil)
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        #expect(router.showsAtlas && router.atlasTilePlace == nil)
    }

    @Test @MainActor func spinOpensOnHomeAndTimelineReturnsToTheProjector() {
        let router = Router()
        SpellCaster.openSpin(router: router)
        #expect(router.paths[.home] == [.spin()])
        #expect(router.viewer == nil)

        let day = LocalClock.date(year: 2019, month: 10, day: 5)
        router.openAllPhotos(on: day)
        #expect(router.allPhotosDay == day)
        #expect(router.paths[.home] == [.spin(), .allPhotos])
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.spin), title: "Spin"))

        router.pop(in: .home)
        router.pop(in: .home)
        SpellCaster.openSpin(startSpinning: true, router: router)
        #expect(router.paths[.home] == [.spin(startSpinning: true)])
    }

    @Test @MainActor func castingSpinStartsThePageAndDuplicateCastsOpenOnlyOnce() {
        let router = Router()
        SpellCaster.cast(.spin, data: SpellDeckData(), router: router)
        SpellCaster.cast(.spin, data: SpellDeckData(), router: router)
        #expect(router.paths[.home] == [.spin(startSpinning: true)])
    }
}

import Testing
@testable import immich_native

struct SpellCasterTests {
    @Test func onlyTheFourActionlessStandInsDontCast() {
        let silent: Set<SpellID> = [.silver, .wideWorld, .goldenHour, .whereItBegan]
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
        for spell: SpellID in [.yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .passport, .impossibleDay] {
            #expect(SpellCaster.casts(spell))
        }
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

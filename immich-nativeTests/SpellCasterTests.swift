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
}

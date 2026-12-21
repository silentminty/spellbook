import Testing
@testable import immich_native

struct SpellCasterTests {
    @Test func onlyTheFourActionlessStandInsDontCast() {
        let silent: Set<SpellID> = [.silver, .wideWorld, .goldenHour, .whereItBegan]
        for spell in SpellID.allCases {
            #expect(SpellCaster.casts(spell) == !silent.contains(spell), "\(spell)")
        }
    }

    @Test func everyRealSpellAndTheTwoWiredStandInsCast() {
        for spell: SpellID in [.yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .passport, .impossibleDay] {
            #expect(SpellCaster.casts(spell))
        }
    }
}

import Testing
import Foundation
@testable import immich_native

private func day(_ iso: String) -> Date { ImmichCoding.parseDate("\(iso)T09:00:00Z")! }

private func ids(_ rows: [SpellBentoRow]) -> [SpellID] { rows.flatMap(\.spells) }

struct SpellBentoHeroTests {
    @Test func usualSizes() {
        for id in [SpellID.colorOfYear, .livePortraits, .lastTrip, .yearsAgoToday] { #expect(id.usualSize == .wide) }
        for id in [SpellID.peopleOverTime, .spin, .play] { #expect(id.usualSize == .small) }
    }

    @Test func yearsAgoTodayIsHeroWhenVisible() {
        let visible: [SpellID] = [.spin, .yearsAgoToday, .play]
        for d in ["2026-12-14", "2026-12-15", "2026-12-16"] {
            #expect(SpellBento.todaysSpell(visible: visible, today: day(d)) == .yearsAgoToday)
        }
    }

    @Test func rotatesWithoutYearsAgoToday() {
        let visible: [SpellID] = [.spin, .play, .lastTrip]
        let a = SpellBento.todaysSpell(visible: visible, today: day("2026-12-14"))
        let aLater = SpellBento.todaysSpell(visible: visible, today: ImmichCoding.parseDate("2026-12-14T23:59:00Z")!)
        let b = SpellBento.todaysSpell(visible: visible, today: day("2026-12-15"))
        let c = SpellBento.todaysSpell(visible: visible, today: day("2026-12-16"))
        let d = SpellBento.todaysSpell(visible: visible, today: day("2026-12-17"))
        #expect(a == aLater)
        #expect(a != b && b != c && c != a)
        #expect(a == d)
        #expect(visible.contains(a!))
        let n = SpellBento.dayNumber(today: day("2026-12-15")) - SpellBento.dayNumber(today: day("2026-12-14"))
        #expect(n == 1)
    }

    @Test func singleSpellIsAlwaysHero() {
        #expect(SpellBento.todaysSpell(visible: [.play], today: day("2026-12-14")) == .play)
    }

    @Test func emptyHasNoHeroAndNoRows() {
        #expect(SpellBento.todaysSpell(visible: [], today: day("2026-12-14")) == nil)
        #expect(SpellBento.pack(visible: [], hero: nil).isEmpty)
    }
}

struct SpellBentoPackTests {
    @Test func heroFirstAsLargeAndNotRepeated() {
        let rows = SpellBento.pack(visible: [.colorOfYear, .livePortraits, .lastTrip], hero: .livePortraits)
        #expect(rows == [.large(.livePortraits), .wide(.colorOfYear), .wide(.lastTrip)])
    }

    @Test func smallsPairInOrder() {
        let rows = SpellBento.pack(visible: [.peopleOverTime, .spin, .play, .colorOfYear], hero: .colorOfYear)
        #expect(rows == [.large(.colorOfYear), .pair(.peopleOverTime, .spin), .wide(.play)])
    }

    @Test func nextSmallIsPulledUpAcrossAWide() {
        let rows = SpellBento.pack(visible: [.peopleOverTime, .lastTrip, .spin, .colorOfYear], hero: nil)
        #expect(rows == [.pair(.peopleOverTime, .spin), .wide(.lastTrip), .wide(.colorOfYear)])
    }

    @Test func loneSmallBecomesWide() {
        #expect(SpellBento.pack(visible: [.spin, .lastTrip], hero: .lastTrip) == [.large(.lastTrip), .wide(.spin)])
        #expect(SpellBento.pack(visible: [.spin], hero: nil) == [.wide(.spin)])
    }

    @Test func heroThatIsSmallStillGetsLarge() {
        let rows = SpellBento.pack(visible: [.play, .spin, .peopleOverTime], hero: .play)
        #expect(rows == [.large(.play), .pair(.spin, .peopleOverTime)])
    }

    @Test func neverDropsOrRepeatsAnySubset() {
        let all = SpellID.defaultOrder
        for mask in 0..<(1 << all.count) {
            let visible = all.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            let hero = SpellBento.todaysSpell(visible: visible, today: day("2026-12-14"))
            let out = ids(SpellBento.pack(visible: visible, hero: hero))
            #expect(out.count == visible.count)
            #expect(Set(out) == Set(visible))
            if let hero { #expect(out.first == hero) }
        }
    }
}

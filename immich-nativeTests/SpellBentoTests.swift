import Testing
import Foundation
@testable import immich_native

private func day(_ iso: String) -> Date { ImmichCoding.parseDate("\(iso)T09:00:00Z")! }

private func ids(_ rows: [SpellBentoRow]) -> [SpellID] { rows.flatMap(\.spells) }

struct SpellBentoHeroTests {
    @Test func usualSizes() {
        for id in [SpellID.yearsAgoToday, .wideWorld, .impossibleDay] { #expect(id.usualSize == .wide) }
        for id in [SpellID.colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport, .goldenHour, .whereItBegan] { #expect(id.usualSize == .small) }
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
        let rows = SpellBento.pack(visible: [.colorOfYear, .impossibleDay, .wideWorld], hero: .impossibleDay)
        #expect(rows == [.large(.impossibleDay), .wide(.colorOfYear), .wide(.wideWorld)])
    }

    @Test func smallsPairInOrder() {
        let rows = SpellBento.pack(visible: [.peopleOverTime, .spin, .play, .colorOfYear], hero: .colorOfYear)
        #expect(rows == [.large(.colorOfYear), .pair(.peopleOverTime, .spin), .wide(.play)])
    }

    @Test func nextSmallIsPulledUpAcrossAWide() {
        let rows = SpellBento.pack(visible: [.peopleOverTime, .wideWorld, .spin, .colorOfYear], hero: nil)
        #expect(rows == [.pair(.peopleOverTime, .spin), .wide(.wideWorld), .wide(.colorOfYear)])
    }

    @Test func loneSmallBecomesWide() {
        #expect(SpellBento.pack(visible: [.spin, .wideWorld], hero: .wideWorld) == [.large(.wideWorld), .wide(.spin)])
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

struct SpellBentoFourColumnTests {
    /// Units (wide = 2 columns, pair = 2 columns) a row occupies, to check there are no holes.
    private func columnsUsed(_ row: SpellBentoRow) -> Int {
        switch row {
        case .large: 4
        case .wide, .pair: 2
        case .join(let a, let b): columnsUsed(a) + columnsUsed(b)
        case .hero(_, let beside): beside.isEmpty ? 4 : 2 + 2
        }
    }

    @Test func defaultKeepsPhoneLayout() {
        let v: [SpellID] = [.colorOfYear, .peopleOverTime, .spin, .wideWorld]
        #expect(SpellBento.pack(visible: v, hero: .colorOfYear) == SpellBento.pack(visible: v, hero: .colorOfYear, columns: 2))
    }

    @Test func nextTilesFillTheSpaceBesideTheHero() {
        let v: [SpellID] = [.yearsAgoToday, .peopleOverTime, .spin, .colorOfYear, .wideWorld, .impossibleDay]
        let rows = SpellBento.pack(visible: v, hero: .yearsAgoToday, columns: 4)
        #expect(rows == [
            .hero(.yearsAgoToday, beside: [.pair(.peopleOverTime, .spin), .wide(.colorOfYear)]),
            .join(.wide(.wideWorld), .wide(.impossibleDay)),
        ])
    }

    @Test func smallsPairBesideTheHero() {
        let v: [SpellID] = [.play, .spin, .peopleOverTime, .colorOfYear]
        let rows = SpellBento.pack(visible: v, hero: .colorOfYear, columns: 4)
        // Three smalls: a pair, and the lone one promoted to wide.
        #expect(rows == [.hero(.colorOfYear, beside: [.pair(.play, .spin), .wide(.peopleOverTime)])])
    }

    @Test func pairsPreferSameKindPartner() {
        let v: [SpellID] = [.yearsAgoToday, .colorOfYear, .impossibleDay, .wideWorld, .peopleOverTime, .spin, .play]
        let rows = SpellBento.pack(visible: v, hero: .yearsAgoToday, columns: 4)
        // Palette is small, so it pairs with the first other small tile; the leftover wide joins the last pair.
        #expect(rows == [
            .hero(.yearsAgoToday, beside: [.pair(.colorOfYear, .peopleOverTime), .wide(.impossibleDay)]),
            .join(.wide(.wideWorld), .pair(.spin, .play)),
        ])
    }

    @Test func loneUnitsSpanOrSplit() {
        // Hero + one wide beside it.
        #expect(SpellBento.pack(visible: [.colorOfYear, .wideWorld], hero: .colorOfYear, columns: 4)
                == [.hero(.colorOfYear, beside: [.wide(.wideWorld)])])
        // Hero alone.
        #expect(SpellBento.pack(visible: [.colorOfYear], hero: .colorOfYear, columns: 4)
                == [.hero(.colorOfYear, beside: [])])
        // Lone wide after the hero block spans the row.
        #expect(SpellBento.pack(visible: [.yearsAgoToday, .colorOfYear, .impossibleDay, .wideWorld], hero: .yearsAgoToday, columns: 4)
                == [.hero(.yearsAgoToday, beside: [.wide(.colorOfYear), .wide(.impossibleDay)]), .wide(.wideWorld)])
        // No hero: rows of four columns only.
        #expect(SpellBento.pack(visible: [.colorOfYear, .wideWorld, .impossibleDay], hero: nil, columns: 4)
                == [.join(.wide(.colorOfYear), .wide(.wideWorld)), .wide(.impossibleDay)])
    }

    @Test func neverDropsRepeatsOrLeavesHolesForAnySubset() {
        let all = SpellID.defaultOrder
        for mask in 0..<(1 << all.count) {
            let visible = all.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            let hero = SpellBento.todaysSpell(visible: visible, today: day("2026-12-14"))
            let rows = SpellBento.pack(visible: visible, hero: hero, columns: 4)
            let out = ids(rows)
            #expect(out.count == visible.count)
            #expect(Set(out) == Set(visible))
            if let hero { #expect(out.first == hero) }
            for (i, row) in rows.enumerated() {
                switch row {
                case .hero(_, let beside): #expect(i == 0 && beside.count <= 2 && beside.allSatisfy { if case .hero = $0 { false } else { true } })
                case .join(let a, let b): #expect(columnsUsed(a) + columnsUsed(b) == 4)
                case .wide: #expect(true) // a lone wide spans all four columns
                case .large, .pair: Issue.record("unexpected full-width row \(row) on four columns")
                }
            }
        }
    }
}

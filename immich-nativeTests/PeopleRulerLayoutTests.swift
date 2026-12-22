import CoreGraphics
import Testing
@testable import immich_native

struct PeopleRulerLayoutTests {
    private let years = Array(2009...2026)

    @Test func everyYearFitsTheWidthAndFewYearsStayCentered() {
        let layout = PeopleRulerLayout(years: years, open: nil, anchor: nil, width: 300)
        #expect(layout.ticks.count == years.count)
        #expect(layout.ticks.first!.x > 0 && layout.ticks.last!.x < 300)
        #expect(layout.open == nil)

        let few = PeopleRulerLayout(years: [2024, 2025], open: nil, anchor: nil, width: 300)
        #expect(few.ticks.map(\.slot) == [52, 52])
        #expect(abs((few.ticks[0].x + few.ticks[1].x) / 2 - 150) < 0.001)
    }

    @Test func anOpenYearSpreadsItsMonthsAndSqueezesTheOthers() {
        let layout = PeopleRulerLayout(years: years, open: 2018, anchor: nil, width: 300)
        let months = layout.ticks.filter { if case .month = $0.kind { return true } else { return false } }
        #expect(months.count == 12)
        #expect(months.first?.kind == .month(201801))
        #expect(months.last?.kind == .month(201812))
        #expect(layout.ticks.count == years.count - 1 + 12)
        let open = try! #require(layout.open)
        #expect(abs(open.upperBound - open.lowerBound - 186) < 0.001)
        // Ticks stay in order left to right.
        #expect(zip(layout.ticks, layout.ticks.dropFirst()).allSatisfy { $0.x < $1.x })
    }

    @Test func newestFirstRunsTheOpenYearDecemberToJanuary() {
        let layout = PeopleRulerLayout(years: years.reversed(), open: 2018, anchor: nil, width: 300, newestFirst: true)
        let months = layout.ticks.filter { if case .month = $0.kind { return true } else { return false } }
        #expect(months.first?.kind == .month(201812))
        #expect(months.last?.kind == .month(201801))
        #expect(zip(layout.ticks, layout.ticks.dropFirst()).allSatisfy { $0.x < $1.x })
    }

    @Test func anchorPutsTheMonthsUnderTheFingerWithinBounds() {
        let at = PeopleRulerLayout(years: years, open: 2018, anchor: 60, width: 300)
        #expect(at.open?.lowerBound == 60)
        let tooFar = PeopleRulerLayout(years: years, open: 2018, anchor: 290, width: 300)
        #expect(tooFar.open!.upperBound <= 300 - 8 * PeopleRulerLayout.minSqueezed + 0.001)
        let first = PeopleRulerLayout(years: years, open: 2009, anchor: 120, width: 300)
        #expect(first.open?.lowerBound == 0)
    }

    @Test func nearestTickAndLabelsKeepTheirDistance() {
        let layout = PeopleRulerLayout(years: years, open: nil, anchor: nil, width: 300)
        #expect(layout.tick(at: 0)?.kind == .year(2009))
        #expect(layout.tick(at: 300)?.kind == .year(2026))
        let labels = layout.labeled(current: .year(2018), gap: 30)
        #expect(labels.contains(.year(2018)))
        let xs = layout.ticks.filter { labels.contains($0.kind) }.map(\.x)
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $1 - $0 >= 30 - 0.001 })
    }
}

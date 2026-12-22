import Testing
import Foundation
import CoreGraphics
@testable import immich_native

private func asset(_ id: String, at seconds: TimeInterval) -> Asset {
    Asset(id: id, fileCreatedAt: Date(timeIntervalSince1970: seconds), localOffsetHours: 0, isImage: true, ratio: 1,
          isFavorite: false, isTrashed: false, thumbhash: nil)
}

struct LibraryDaysTests {
    // 3 columns, 100 pt tiles, 4 pt gaps, 52 pt month header.
    let g = DaysGeometry(columns: 3, tile: 100, gap: 4, monthHeader: 52)

    @Test func dayCountsFollowRunsOfOneDay() {
        let day: TimeInterval = 86_400
        let base: TimeInterval = 1_700_000_000 - 1_700_000_000.truncatingRemainder(dividingBy: day) + 3600
        let a = [asset("a", at: base + 2 * day), asset("b", at: base + 2 * day + 60), asset("c", at: base + day), asset("d", at: base)]
        #expect(LibraryDays.dayCounts(a) == [2, 1, 1])
        #expect(LibraryDays.dayCounts([]) == [])
        #expect(LibraryDays.starts([2, 1, 4]) == [0, 2, 3])
    }

    @Test func unloadedMonthIsPlainRows() {
        let plan = g.plan(DaysMonthShape(items: 7, days: []))
        // 3 rows: 3 * 100 + 2 * 4, plus header and bottom inset (as the plain flow layout had).
        #expect(plan.height == 52 + 308 + DaysGeometry.bottomInset)
        #expect(g.itemFrame(4, in: plan) == CGRect(x: 104, y: 52 + 104, width: 100, height: 100))
    }

    @Test func eachDayStartsANewRowUnderItsHeader() {
        let plan = g.plan(DaysMonthShape(items: 5, days: [4, 1]))
        let d = DaysGeometry.dayHeader
        #expect(plan.starts == [0, 4])
        #expect(plan.tops == [0, d + 204 + 4])
        #expect(plan.height == 52 + (d + 204) + 4 + (d + 100) + DaysGeometry.bottomInset)
        // Item 3 wraps to the second row of day 0; item 4 opens day 1 on a new row.
        #expect(g.itemFrame(3, in: plan) == CGRect(x: 0, y: 52 + d + 104, width: 100, height: 100))
        #expect(g.itemFrame(4, in: plan) == CGRect(x: 0, y: 52 + plan.tops[1] + d, width: 100, height: 100))
        #expect(g.day(of: 3, in: plan) == 0)
        #expect(g.day(of: 4, in: plan) == 1)
        #expect(g.dayHeaderFrame(1, in: plan, width: 320) == CGRect(x: 0, y: 52 + plan.tops[1], width: 320, height: d))
    }

    @Test func visibleItemsOfABand() {
        // Rows from y 0: row 0 = 0...100, row 1 = 104...204.
        #expect(g.items(count: 7, rowsTop: 0, minY: 0, maxY: 50) == 0..<3)
        #expect(g.items(count: 7, rowsTop: 0, minY: 110, maxY: 120) == 3..<6)
        #expect(g.items(count: 7, rowsTop: 0, minY: -500, maxY: 10_000) == 0..<7)
        #expect(g.items(count: 7, rowsTop: 500, minY: 0, maxY: 100).isEmpty)
    }
}

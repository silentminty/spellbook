import Foundation
import Testing
@testable import immich_native

struct PalettePageLayoutTests {
    @Test func opensOnTheCurrentMonthOrDecemberInAnEarlierYear() {
        let july = LocalClock.date(year: 2026, month: 7)
        #expect(PalettePageLayout.initialChip(year: 2026, today: july) == 6)
        #expect(PalettePageLayout.initialChip(year: 2025, today: july) == 11)
        #expect(PalettePageLayout.initialChip(year: 2026, today: LocalClock.date(year: 2026)) == 0)
    }

    @Test func yearArrowsStepToTheNearestYearWithPhotosAndStopAtTheEnds() {
        let years = [2026, 2024, 2021]
        #expect(PalettePageLayout.adjacentYear(2026, in: years, older: true) == 2024)
        #expect(PalettePageLayout.adjacentYear(2024, in: years, older: true) == 2021)
        #expect(PalettePageLayout.adjacentYear(2021, in: years, older: true) == nil)
        #expect(PalettePageLayout.adjacentYear(2021, in: years, older: false) == 2024)
        #expect(PalettePageLayout.adjacentYear(2026, in: years, older: false) == nil)
        #expect(PalettePageLayout.adjacentYear(2025, in: years, older: false) == 2026)
        #expect(PalettePageLayout.adjacentYear(2026, in: [], older: true) == nil)
    }

    @Test(arguments: [288.0, 358.0, 600.0])
    func fanKeepsItsTargetsWithinThePageAndSeparatesThem(width: CGFloat) {
        let layout = PaletteFanLayout(width: width)
        let chips = 0...PalettePageLayout.labelIndex
        for chip in chips {
            let target = layout.tip(for: chip)
            #expect(target.x >= 22 && target.x <= width - 22)
            #expect(target.y >= 22 && target.y <= layout.height - 22)
            for other in chips where other > chip {
                let next = layout.tip(for: other)
                #expect(hypot(target.x - next.x, target.y - next.y) >= 44)
            }
        }
        #expect(chips.map { layout.angle(for: $0) }.sorted() == chips.map { layout.angle(for: $0) })
        #expect(layout.angle(for: 0) < 0 && layout.angle(for: PalettePageLayout.labelIndex) > 0)
    }
}

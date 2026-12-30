import Foundation
import Testing
@testable import SpellBook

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

    @Test(arguments: [288.0, 358.0, 600.0, 740.0, 940.0])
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

    @Test func fanFillsThePageWithoutOutgrowingItsHeight() {
        #expect(PaletteFanLayout.width(fitting: CGSize(width: 700, height: 2000)) == 700)
        let short = PaletteFanLayout.width(fitting: CGSize(width: 900, height: 520))
        #expect(short < 900 && PaletteFanLayout(width: short).height <= 520)
        #expect(PaletteFanLayout.width(fitting: CGSize(width: 900, height: 10)) == 288)
    }

    @Test func photosStandBesideTheFanOnlyOnAWidePage() {
        #expect(PalettePageLayout.usesSidePanel(CGSize(width: 1180, height: 776)))
        #expect(!PalettePageLayout.usesSidePanel(CGSize(width: 820, height: 1136)))
        #expect(!PalettePageLayout.usesSidePanel(CGSize(width: 700, height: 600)))
        #expect(PalettePageLayout.photoColumns(width: 364) == 3)
        #expect(PalettePageLayout.photoColumns(width: 772) == 5)
    }

    @Test func arrowKeysSkipMonthsAheadAndStopAtTheEnds() {
        let page = SpellPalette.build([], year: 2026, today: LocalClock.date(year: 2026, month: 3))
        #expect(PalettePageLayout.chip(after: 1, step: 1, in: page) == 2)
        #expect(PalettePageLayout.chip(after: 2, step: 1, in: page) == PalettePageLayout.labelIndex)
        #expect(PalettePageLayout.chip(after: PalettePageLayout.labelIndex, step: -1, in: page) == 2)
        #expect(PalettePageLayout.chip(after: 0, step: -1, in: page) == nil)
        #expect(PalettePageLayout.chip(after: PalettePageLayout.labelIndex, step: 1, in: page) == nil)
    }
}

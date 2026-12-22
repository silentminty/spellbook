import Testing
import UIKit
@testable import immich_native

struct LibraryLayoutTests {
    /// Tile side times columns plus the gaps never overflows the width, and is nearly all of it.
    private func fits(_ level: ZoomLevel, regular: Bool, width: CGFloat, columns expected: Int) {
        let columns = level.columns(regular: regular)
        #expect(columns == expected)
        let side = LibraryFlowLayout.tileSide(level: level, regular: regular, width: width, scale: 2)
        let used = side * CGFloat(columns) + level.spacing * CGFloat(columns - 1)
        #expect(used <= width)
        #expect(width - used < CGFloat(columns) / 2)   // each tile loses under one device pixel (0.5 pt at 2x)
    }

    @Test func iPadColumnsPerLevel() {
        fits(.days, regular: true, width: 1032, columns: 6)
        fits(.months, regular: true, width: 1032, columns: 8)
        fits(.months5, regular: true, width: 1032, columns: 10)
        fits(.years, regular: true, width: 1032, columns: 24)
    }

    @Test func iPhoneColumnsPerLevel() {
        fits(.days, regular: false, width: 402, columns: 3)
        fits(.months, regular: false, width: 402, columns: 4)
        fits(.months5, regular: false, width: 402, columns: 5)
        fits(.years, regular: false, width: 402, columns: 14)
    }

    @Test func levelsRunFromDaysToYears() {
        #expect(LibraryLevels.order == [.days, .months, .months5, .years])
    }

    @Test func columnsGrowStepByStepAcrossTheLevels() {
        for regular in [false, true] {
            let columns = LibraryLevels.order.map { $0.columns(regular: regular) }
            #expect(columns == columns.sorted())
            #expect(Set(columns).count == columns.count)
        }
    }

    @Test func fiveAcrossIsAMosaicLevelWithRoomForAHero() {
        #expect(ZoomLevel.months5.isMosaic && ZoomLevel.months.isMosaic)
        #expect(!ZoomLevel.days.isMosaic && !ZoomLevel.years.isMosaic)
        #expect(MosaicGeometry.heroBesideCount(columns: ZoomLevel.months5.columns(regular: false)) == 6)
        #expect(MosaicGeometry.heroBesideCount(columns: ZoomLevel.months5.columns(regular: true)) == 16)
    }

    @Test func timelineGridKeepsItsThreeLevels() {
        #expect(ZoomLevel.timelineLevels == [.years, .months, .days])
    }
}

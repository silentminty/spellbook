import CoreGraphics
import Testing

@testable import SpellBook

struct PadBentoTests {
    private typealias Spot = PadBento.Spot

    /// Every cell a spot covers, as "column,row".
    private func cells(_ spots: [Spot]) -> [String] {
        spots.flatMap { spot in
            (spot.column..<spot.column + spot.columns).flatMap { column in
                (spot.row..<spot.row + spot.rows).map { "\(column),\($0)" }
            }
        }
    }

    @Test(arguments: PadBento.Board.allCases)
    func everyNumberOfTilesFillsTheGridOnce(board: PadBento.Board) {
        for count in 1...11 {
            let spots = PadBento.spots(count: count, on: board)
            let covered = cells(spots)
            #expect(spots.count == count, "\(count) tiles")
            #expect(covered.count == 24 && Set(covered).count == 24, "\(count) tiles")
            #expect(
                spots.allSatisfy {
                    $0.column >= 0 && $0.row >= 0 && $0.column + $0.columns <= board.columns
                        && $0.row + $0.rows <= board.rows
                }, "\(count) tiles")
        }
    }

    @Test func allElevenSpotsAreTheOnesOfTheSpec() {
        let wide = PadBento.spots(count: 11, on: .wide)
        let tall = PadBento.spots(count: 11, on: .tall)

        #expect(wide[0] == Spot(0, 0, 2, 2) && wide[4] == Spot(2, 2, 1, 2) && wide[10] == Spot(4, 3, 2, 1))
        #expect(tall[2] == Spot(0, 2, 2, 2) && tall[6] == Spot(2, 4, 2, 1) && tall[10] == Spot(2, 5, 2, 1))
    }

    @Test func joinedSpotsKeepTheLowerNumber() {
        #expect(PadBento.spots(count: 10, on: .wide)[7] == Spot(0, 3, 2, 1))
        // Six tiles are all 2 × 2.
        for board in PadBento.Board.allCases {
            #expect(PadBento.spots(count: 6, on: board).allSatisfy { $0.columns == 2 && $0.rows == 2 })
        }
        #expect(PadBento.spots(count: 2, on: .wide) == [Spot(0, 0, 6, 2), Spot(0, 2, 6, 2)])
        #expect(PadBento.spots(count: 2, on: .tall) == [Spot(0, 0, 4, 4), Spot(0, 4, 4, 2)])
    }

    @Test func aTileDrawsInTheStyleClosestToItsSpot() {
        #expect(Spot(0, 0, 1, 1).style == .small && Spot(0, 0, 1, 2).style == .small)
        #expect(Spot(0, 0, 2, 1).style == .wide)
        #expect(Spot(0, 0, 2, 2).style == .large && Spot(0, 0, 6, 4).style == .large)
    }

    @Test func everyActiveSpellHasAPlaceInTheFirstOrder() {
        let order = PadBento.firstOrder

        #expect(Set(order).count == order.count && order.count == 11)
        #expect(order[1] == .today)
        #expect(SpellID.activeOrder.allSatisfy { order.contains(.spell($0)) })
    }

    @Test func tilesKeepTheFirstOrderAndTodayAlwaysStays() {
        #expect(PadBento.tiles([.wideWorld, .yearsAgoToday]) == [.spell(.yearsAgoToday), .today, .spell(.wideWorld)])
        #expect(PadBento.tiles([]) == [.today])
        #expect(PadBento.tiles(SpellID.activeOrder) == PadBento.firstOrder)
    }

    /// Windows inside their safe edges, from where the grid starts down: iPad mini to 13-inch, both ways round.
    @Test(arguments: [
        CGSize(width: 744, height: 990), CGSize(width: 1133, height: 610), CGSize(width: 820, height: 1040),
        CGSize(width: 1180, height: 680), CGSize(width: 1032, height: 1230), CGSize(width: 1376, height: 880),
    ])
    func theGridFitsTheWindow(area: CGSize) {
        let board = PadBento.Board(window: area.width > area.height ? CGSize(width: 2, height: 1) : .zero)
        for count in 1...11 {
            let grid = PadBento.grid(PadBento.spots(count: count, on: board), on: board, in: area)
            #expect(abs(grid.height - area.height) < 0.001)
            #expect(abs((grid.frames.map(\.minX).min() ?? 0) - 28) < 0.001)
            #expect(abs((grid.frames.map(\.maxX).max() ?? 0) - (area.width - 28)) < 0.001)
            #expect(abs((grid.frames.map(\.maxY).max() ?? 0) - (area.height - 28)) < 0.001)
            for (i, a) in grid.frames.enumerated() {
                #expect(grid.frames.dropFirst(i + 1).allSatisfy { !a.intersects($0) })
            }
        }
    }

    @Test func neighborsAreAGapApart() {
        let grid = PadBento.grid(
            PadBento.spots(count: 11, on: .wide), on: .wide, in: CGSize(width: 1180, height: 680))

        #expect(abs(grid.frames[1].minX - grid.frames[0].maxX - 14) < 0.001)
        #expect(abs(grid.frames[3].minY - grid.frames[0].maxY - 14) < 0.001)
    }

    @Test func theWindowSaysWideOrTall() {
        #expect(PadBento.Board(window: CGSize(width: 1376, height: 1032)) == .wide)
        #expect(PadBento.Board(window: CGSize(width: 900, height: 900)) == .wide)
        #expect(PadBento.Board(window: CGSize(width: 744, height: 1133)) == .tall)
    }

    @Test func aVeryShortWindowKeepsCellsAt110AndScrolls() {
        let area = CGSize(width: 1000, height: 400)
        let grid = PadBento.grid(PadBento.spots(count: 11, on: .wide), on: .wide, in: area)

        #expect(grid.frames[5].height == 110)
        // Four rows of 110, three gaps of 14 and the margin.
        #expect(grid.height == 510)
        #expect(grid.height > area.height)
    }

    @Test func artGrowsOnlyInSpotsBiggerThanTheIPhonesTile() {
        #expect(PadBento.artScale(.large, in: CGSize(width: 250, height: 210)) == 1)
        #expect(PadBento.artScale(.large, in: CGSize(width: 560, height: 700)) == 2)
        #expect(PadBento.artScale(.small, in: CGSize(width: 175, height: 340)) == 1)
    }
}

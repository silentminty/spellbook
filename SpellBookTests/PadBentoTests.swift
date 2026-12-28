import CoreGraphics
import Foundation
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

    // MARK: Moving

    private let first = PadBento.firstOrder

    /// The frames of the spots on a wide iPad, for as many tiles as `visible` leaves.
    private func frames(_ visible: [SpellID]) -> [CGRect] {
        let spots = PadBento.spots(count: PadBento.tiles(visible).count, on: .wide)
        return PadBento.grid(spots, on: .wide, in: CGSize(width: 1180, height: 680)).frames
    }

    private func center(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    @Test func theTileInTheHandTradesPlacesWithTheOneUnderTheFinger() throws {
        let frames = frames(SpellID.activeOrder)
        let next = try #require(
            PadBento.dragging(
                .today, to: center(frames[4]), lifted: first, visible: SpellID.activeOrder, frames: frames))

        #expect(next[4] == .today && next[1] == .spell(.impossibleDay))
        #expect(next.indices.filter { next[$0] != first[$0] } == [1, 4])
    }

    @Test func aTradeStartsFromTheOrderAtLiftingSoPassedTilesGoBack() throws {
        let frames = frames(SpellID.activeOrder)
        func drag(to spot: Int) -> [TableObject]? {
            PadBento.dragging(
                .today, to: center(frames[spot]), lifted: first, visible: SpellID.activeOrder, frames: frames)
        }

        // Over one tile and on to another: only the second has moved.
        let passed = try #require(drag(to: 4))
        let onward = try #require(drag(to: 6))
        #expect(passed[1] == first[4])
        #expect(onward == PadBento.trading(.today, with: first[6], in: first))
        #expect(onward[4] == first[4])
        // A resting finger gets the same answer again, and its own spot gives the order it was lifted from.
        #expect(drag(to: 6) == onward)
        #expect(drag(to: 1) == first)
    }

    @Test func overAGapOrOutsideTheGridNothingIsDecided() {
        let frames = frames(SpellID.activeOrder)
        let gap = CGPoint(x: frames[0].maxX + PadBento.gap / 2, y: frames[0].midY)

        for point in [gap, CGPoint(x: 4, y: 4), CGPoint(x: 600, y: 2000), CGPoint(x: 600, y: -20)] {
            #expect(
                PadBento.dragging(.today, to: point, lifted: first, visible: SpellID.activeOrder, frames: frames)
                    == nil)
        }
    }

    @Test func hiddenSpellsKeepTheirPlacesWhenOthersTrade() throws {
        // Atlas and Trips aren't on Home.
        let visible = SpellID.activeOrder.filter { $0 != .passport && $0 != .lastTrip }
        let frames = frames(visible)
        let tiles = PadBento.tiles(visible)
        let next = try #require(
            PadBento.dragging(
                .spell(.yearsAgoToday), to: center(frames[5]), lifted: first, visible: visible, frames: frames))

        #expect(next.count == 11)
        #expect(next.firstIndex(of: .spell(.passport)) == 2 && next.firstIndex(of: .spell(.lastTrip)) == 6)
        #expect(PadBento.tiles(visible, in: next)[5] == .spell(.yearsAgoToday))
        #expect(PadBento.tiles(visible, in: next)[0] == tiles[5])
    }

    @Test func movingEarlierOrLaterSkipsWhatIsNotOnHome() {
        let visible = SpellID.activeOrder.filter { $0 != .passport }
        let tiles = PadBento.tiles(visible)

        let later = PadBento.moving(.today, earlier: false, in: first, tiles: tiles)
        #expect(PadBento.tiles(visible, in: later)[2] == .today)
        #expect(later.firstIndex(of: .spell(.passport)) == 2)
        #expect(PadBento.moving(.today, earlier: true, in: later, tiles: PadBento.tiles(visible, in: later)) == first)
    }

    @Test func movingStopsAtEitherEnd() {
        let tiles = PadBento.tiles(SpellID.activeOrder)

        #expect(PadBento.moving(tiles[0], earlier: true, in: first, tiles: tiles) == first)
        #expect(PadBento.moving(tiles[10], earlier: false, in: first, tiles: tiles) == first)
        #expect(PadBento.moving(.spell(.play), earlier: false, in: first, tiles: tiles) == first)
    }

    @Test func aMissingSpellComesInAtItsPlaceInTheFirstOrder() {
        #expect(PadBento.order(saved: []) == first)
        let withoutAtlas = first.map(\.key).filter { $0 != SpellID.passport.rawValue }
        #expect(PadBento.order(saved: withoutAtlas) == first)
        // Also in an order the user changed, and once each.
        let order = PadBento.order(saved: ["spin", "today", "spin"])
        #expect(order.count == 11 && Set(order).count == 11)
        #expect(order[2] == .spell(.passport) && order[10] == .spell(.wideWorld))
    }

    @Test func theOrderIsSavedAndReadBackWithUnknownIdsKeptInPlace() {
        let defaults = throwawayDefaults()
        defaults.set(["today", "from-a-newer-version", "play", "spin"], forKey: PadBentoOrderStore.key)
        let store = PadBentoOrderStore(store: defaults)

        let loaded = store.load()
        #expect(loaded.count == 11 && !loaded.contains(.spell(.play)))

        let moved = PadBento.trading(.today, with: .spell(.wideWorld), in: loaded)
        store.save(moved)

        #expect(store.load() == moved)
        let saved = defaults.stringArray(forKey: PadBentoOrderStore.key) ?? []
        #expect(saved.count == 13)
        #expect(saved[1] == "from-a-newer-version" && saved[2] == "play")
    }

    @Test func movingATileHereLeavesTheIPhonesOrderAndSizesAlone() {
        let defaults = throwawayDefaults()
        let preferences = SpellPreferences(store: defaults, isPad: true)
        preferences.setOrder([.spin, .yearsAgoToday])
        preferences.setSize(.large, of: .spin)
        let before = preferences.arrangement

        PadBentoOrderStore(store: defaults).save(PadBento.trading(.today, with: .spell(.spin), in: first))

        #expect(preferences.arrangement.order == before.order)
        #expect(preferences.arrangement.sizes == before.sizes)
        // And its key is none of the ones that sync.
        #expect(
            ![SpellPreferences.orderKey, SpellPreferences.sizesKey, SpellPreferences.hiddenKey, TableMovesStore.key]
                .contains(PadBentoOrderStore.key))
    }

    @Test @MainActor func puttingASpellBackOnIPadOnlyUnhidesIt() {
        let defaults = throwawayDefaults()
        let preferences = SpellPreferences(store: defaults, isPad: true)
        preferences.setOrder(SpellID.activeOrder)
        preferences.setHidden(.spin, true)
        let deck = SpellDeck(preferences: preferences)

        deck.unhide(.spin)

        #expect(!deck.arrangement.hidden.contains(.spin) && preferences.hidden.isEmpty)
        #expect(deck.arrangement.order == SpellID.activeOrder && preferences.order == SpellID.activeOrder)
    }

    @Test @MainActor func aLiftedTileStaysUnderTheFingerWhenItChangesShape() {
        let lift = HomeLift(
            HomeTileTouch(
                item: TableObject.today, point: CGPoint(x: 250, y: 150),
                frame: CGRect(x: 200, y: 100, width: 200, height: 100)),
            order: first)

        #expect(lift.origin(of: CGSize(width: 200, height: 100)) == CGPoint(x: 200, y: 100))
        #expect(lift.origin(of: CGSize(width: 400, height: 400)) == CGPoint(x: 150, y: -50))
    }

    private func throwawayDefaults() -> UserDefaults {
        let name = "PadBentoTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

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
        for count in 1...10 {
            let spots = PadBento.spots(count: count, on: board)
            let covered = cells(spots)
            #expect(spots.count == count, "\(count) tiles")
            #expect(
                covered.count == board.columns * board.rows && Set(covered).count == covered.count, "\(count) tiles")
            #expect(
                spots.allSatisfy {
                    $0.column >= 0 && $0.row >= 0 && $0.column + $0.columns <= board.columns
                        && $0.row + $0.rows <= board.rows
                }, "\(count) tiles")
        }
    }

    @Test func allTenSpotsMatchTheSpec() {
        #expect(
            PadBento.spots(count: 10, on: .wide) == [
                Spot(0, 0, 2, 2), Spot(2, 0, 2, 2), Spot(4, 0, 2, 2), Spot(4, 2, 2, 1), Spot(0, 2, 2, 1),
                Spot(2, 2, 2, 1), Spot(4, 3, 2, 1), Spot(0, 3, 2, 1), Spot(2, 3, 1, 1), Spot(3, 3, 1, 1),
            ])
        #expect(
            PadBento.spots(count: 10, on: .tall) == [
                Spot(0, 0, 2, 2), Spot(2, 0, 2, 2), Spot(0, 2, 1, 2), Spot(1, 2, 1, 1), Spot(2, 2, 2, 1),
                Spot(2, 3, 2, 1), Spot(1, 3, 1, 1), Spot(2, 4, 2, 1), Spot(0, 4, 1, 1), Spot(1, 4, 1, 1),
            ])
    }

    @Test func joinedSpotsKeepTheLowerNumber() {
        #expect(PadBento.spots(count: 6, on: .wide).allSatisfy { $0.columns == 2 && $0.rows == 2 })
        #expect(PadBento.spots(count: 2, on: .wide) == [Spot(0, 0, 4, 4), Spot(4, 0, 2, 4)])
        #expect(PadBento.spots(count: 2, on: .tall) == [Spot(0, 0, 4, 2), Spot(0, 2, 4, 3)])
        #expect(PadBento.spots(count: 0, on: .tall).isEmpty)
        #expect(PadBento.grid([], on: .tall, width: 744).height == 0)
    }

    @Test func aTileDrawsInTheStyleClosestToItsSpot() {
        #expect(Spot(0, 0, 1, 1).style == .small && Spot(0, 0, 1, 2).style == .small)
        #expect(Spot(0, 0, 2, 1).style == .wide)
        #expect(Spot(0, 0, 2, 2).style == .large && Spot(0, 0, 6, 4).style == .large)
    }

    @Test func everyActiveSpellHasAPlaceInTheFirstOrder() {
        let order = PadBento.firstOrder

        #expect(Set(order).count == order.count && order.count == 10)
        #expect(!order.contains(.today))
        #expect(SpellID.activeOrder.allSatisfy { order.contains(.spell($0)) })
    }

    @Test func tilesKeepTheFirstOrderAndCanAllBeHidden() {
        #expect(PadBento.tiles([.wideWorld, .yearsAgoToday]) == [.spell(.yearsAgoToday), .spell(.wideWorld)])
        #expect(PadBento.tiles([]) == [])
        #expect(PadBento.tiles(SpellID.activeOrder) == PadBento.firstOrder)
    }

    @Test(arguments: [
        CGSize(width: 744, height: 1133), CGSize(width: 1133, height: 744), CGSize(width: 820, height: 1180),
        CGSize(width: 1180, height: 820), CGSize(width: 1032, height: 1376), CGSize(width: 1376, height: 1032),
        CGSize(width: 700, height: 600), CGSize(width: 1000, height: 1000),
    ])
    func theGridAndPhotosStayInsideTheMargins(window: CGSize) throws {
        let board = PadBento.Board(window: window)
        let width = window.width - 24
        for count in 1...10 {
            let grid = PadBento.grid(PadBento.spots(count: count, on: board), on: board, width: width)
            #expect(abs((grid.frames.map(\.minX).min() ?? 0) - 28) < 0.001)
            #expect(abs((grid.frames.map(\.maxX).max() ?? 0) - (width - 28)) < 0.001)
            #expect(abs((grid.frames.map(\.maxY).max() ?? 0) - grid.height) < 0.001)
            for (i, frame) in grid.frames.enumerated() {
                #expect(grid.frames.dropFirst(i + 1).allSatisfy { !frame.intersects($0) })
            }
        }
        for count in 0...7 {
            let photos = PadBento.Photos(window: window, safeWidth: width, dayCount: count)
            let fan = photos.fan
            let card = CGRect(
                x: fan.midX - photos.card.width / 2, y: 10, width: photos.card.width, height: photos.card.height)
            #expect(fan.minX == 28 && fan.maxX <= width - 28)
            #expect(fan.contains(card) && card.height >= 340)
            #expect(abs(card.width - card.height * 0.786) < 0.001)
            if count < 2 {
                #expect(photos.days == nil && fan.maxX == width - 28)
                continue
            }
            let days = try #require(photos.days)
            #expect(days.minX >= 28 && days.maxX == width - 28)
            #expect(!fan.intersects(days) && !card.intersects(days))
            #expect(photos.height == days.maxY)
            if board == .wide {
                #expect(photos.columns == 2 && days.minX - fan.maxX == 40)
                #expect(days.height == fan.height && days.width == max(280, window.width / 4))
            } else {
                #expect(photos.columns == min(6, count) && days.minY - fan.maxY == 14)
                #expect(days.height == 146 + 44 && card.width <= 0.64 * window.width + 0.001)
            }
        }
    }

    @Test func cardSizesFollowTheWindow() {
        let wide = PadBento.Photos(window: CGSize(width: 1180, height: 820), safeWidth: 1180, dayCount: 6)
        let tall = PadBento.Photos(window: CGSize(width: 820, height: 1180), safeWidth: 820, dayCount: 6)
        let short = PadBento.Photos(window: CGSize(width: 700, height: 600), safeWidth: 700, dayCount: 6)
        #expect(abs(wide.card.height - 500.2) < 0.001)
        #expect(abs(tall.card.height - 660.8) < 0.001)
        #expect(short.card.height == 340)
    }

    @Test func theGridGrowsWithWidthAndKeepsCellsAtLeast140High() {
        let spots = PadBento.spots(count: 10, on: .wide)
        let small = PadBento.grid(spots, on: .wide, width: 1000)
        let large = PadBento.grid(spots, on: .wide, width: 1180)
        #expect(small.frames[8].height == 140 && small.height == 602)
        #expect(abs(large.frames[8].height - 175.6666667 * 0.94) < 0.001)
        #expect(abs(large.frames[1].minX - large.frames[0].maxX - 14) < 0.001)
        #expect(abs(large.frames[3].minY - large.frames[2].maxY - 14) < 0.001)
    }

    @Test func theWindowSaysWideOrTall() {
        #expect(PadBento.Board(window: CGSize(width: 1000, height: 1000)) == .wide)
        #expect(PadBento.Board(window: CGSize(width: 999, height: 600)) == .tall)
        #expect(PadBento.Board(window: CGSize(width: 1032, height: 1376)) == .tall)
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
        return PadBento.grid(spots, on: .wide, width: 1180).frames
    }

    private func center(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    @Test func theTileInTheHandTradesPlacesWithTheOneUnderTheFinger() throws {
        let frames = frames(SpellID.activeOrder)
        let next = try #require(
            PadBento.dragging(
                .spell(.passport), to: center(frames[4]), lifted: first, visible: SpellID.activeOrder, frames: frames))

        #expect(next[4] == .spell(.passport) && next[1] == .spell(.peopleOverTime))
        #expect(next.indices.filter { next[$0] != first[$0] } == [1, 4])
    }

    @Test func aTradeStartsFromTheOrderAtLiftingSoPassedTilesGoBack() throws {
        let frames = frames(SpellID.activeOrder)
        func drag(to spot: Int) -> [TableObject]? {
            PadBento.dragging(
                .spell(.passport), to: center(frames[spot]), lifted: first, visible: SpellID.activeOrder, frames: frames
            )
        }

        // Over one tile and on to another: only the second has moved.
        let passed = try #require(drag(to: 4))
        let onward = try #require(drag(to: 6))
        #expect(passed[1] == first[4])
        #expect(onward == PadBento.trading(.spell(.passport), with: first[6], in: first))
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
                PadBento.dragging(
                    .spell(.passport), to: point, lifted: first, visible: SpellID.activeOrder, frames: frames)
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

        #expect(next.count == 10)
        #expect(next.firstIndex(of: .spell(.passport)) == 1 && next.firstIndex(of: .spell(.lastTrip)) == 5)
        #expect(PadBento.tiles(visible, in: next)[5] == .spell(.yearsAgoToday))
        #expect(PadBento.tiles(visible, in: next)[0] == tiles[5])
    }

    @Test func movingEarlierOrLaterSkipsWhatIsNotOnHome() {
        let visible = SpellID.activeOrder.filter { $0 != .passport }
        let tiles = PadBento.tiles(visible)

        let later = PadBento.moving(.spell(.yearsAgoToday), earlier: false, in: first, tiles: tiles)
        #expect(PadBento.tiles(visible, in: later)[1] == .spell(.yearsAgoToday))
        #expect(later.firstIndex(of: .spell(.passport)) == 1)
        #expect(
            PadBento.moving(.spell(.yearsAgoToday), earlier: true, in: later, tiles: PadBento.tiles(visible, in: later))
                == first)
    }

    @Test func movingStopsAtEitherEnd() {
        let tiles = PadBento.tiles(SpellID.activeOrder)

        #expect(PadBento.moving(tiles[0], earlier: true, in: first, tiles: tiles) == first)
        #expect(PadBento.moving(tiles[9], earlier: false, in: first, tiles: tiles) == first)
        #expect(PadBento.moving(.spell(.play), earlier: false, in: first, tiles: tiles) == first)
    }

    @Test func aMissingSpellComesInAtItsPlaceInTheFirstOrder() {
        #expect(PadBento.order(saved: []) == first)
        let withoutAtlas = first.map(\.key).filter { $0 != SpellID.passport.rawValue }
        #expect(PadBento.order(saved: withoutAtlas) == first)
        // Also in an order the user changed, and once each.
        let order = PadBento.order(saved: ["spin", "today", "spin"])
        #expect(order.count == 10 && Set(order).count == 10)
        #expect(order[1] == .spell(.passport) && order[9] == .spell(.colorOfYear))
    }

    @Test func theOrderIsSavedAndReadBackWithUnknownIdsKeptInPlace() {
        let defaults = throwawayDefaults()
        defaults.set(["today", "from-a-newer-version", "play", "spin"], forKey: PadBentoOrderStore.key)
        let store = PadBentoOrderStore(store: defaults)

        let loaded = store.load()
        #expect(loaded.count == 10 && !loaded.contains(.spell(.play)))

        let moved = PadBento.trading(.spell(.passport), with: .spell(.wideWorld), in: loaded)
        store.save(moved)

        #expect(store.load() == moved)
        let saved = defaults.stringArray(forKey: PadBentoOrderStore.key) ?? []
        #expect(saved.count == 13 && saved[0] == "today")
        #expect(saved[1] == "from-a-newer-version" && saved[2] == "play")
    }

    @Test func movingATileHereLeavesTheIPhonesOrderAndSizesAlone() {
        let defaults = throwawayDefaults()
        let preferences = SpellPreferences(store: defaults, isPad: true)
        preferences.setOrder([.spin, .yearsAgoToday])
        preferences.setSize(.large, of: .spin)
        let before = preferences.arrangement

        PadBentoOrderStore(store: defaults).save(PadBento.trading(.spell(.passport), with: .spell(.spin), in: first))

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
                item: TableObject.spell(.passport), point: CGPoint(x: 250, y: 150),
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

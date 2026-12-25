import Testing
import Foundation
import CoreGraphics
@testable import immich_native

nonisolated private let objects: Set<TableObject> = Set(
    [.today, .allPhotos] + SpellID.activeOrder.map(TableObject.spell)
)

nonisolated private let phones: [CGSize] = [CGSize(width: 375, height: 647), CGSize(width: 440, height: 860)]

/// Moves that pile things up, send them across the table or past its edges.
nonisolated private let shuffles: [TableMoves] = [
    // The pile goes to the bottom and the last row to the top.
    TableMoves().putting(.today, at: CGSize(width: 0, height: 1800)).putting(
        .spell(.wideWorld), at: CGSize(width: -40, height: -2300)),
    // Everything heaped near the bottom, then near the top.
    objects.reduce(TableMoves()) { $0.putting($1, at: CGSize(width: 0, height: 5000)) },
    objects.reduce(TableMoves()) { $0.putting($1, at: CGSize(width: 0, height: -5000)) },
    // Two objects on one spot in the middle.
    TableMoves().putting(.spell(.silver), at: CGSize(width: -125, height: 750)).putting(
        .spell(.spin), at: CGSize(width: -67, height: 0)),
]

struct TableMovesTests {
    @Test func aPutDownObjectGoesOnTop() {
        let moves = TableMoves().putting(.today, at: CGSize(width: 1, height: 2)).putting(.spell(.spin), at: .zero)
        #expect(moves.rank(of: .today) == 0)
        #expect(moves.rank(of: .spell(.spin)) == 1)
        let again = moves.putting(.today, at: CGSize(width: 3, height: 4))
        #expect(again.rank(of: .today) == 1)
        #expect(again.offset(of: .today) == CGSize(width: 3, height: 4))
        #expect(again.moves.count == 2)
        #expect(again.offset(of: .allPhotos) == nil)
    }

    @Test func unknownEntriesAreIgnoredAndKept() {
        let moves = TableMoves([.init(id: "a-later-spell", x: 5, y: 5)]).putting(
            .spell(.silver), at: CGSize(width: 9, height: 9))
        let layout = SpellTable.layout(objects, width: 390, moves: moves)
        #expect(layout.places.filter { $0.rank != nil }.map(\.object) == [.spell(.silver)])
        #expect(moves.tidied().moves.map(\.id) == ["a-later-spell"])
    }

    @Test func placesAreSavedAndReadBack() {
        let store = MovesStore()
        #expect(TableMovesStore(store: store).load() == TableMoves())
        let moves = TableMoves().putting(.allPhotos, at: CGSize(width: -12.5, height: 40))
        TableMovesStore(store: store).save(moves)
        #expect(TableMovesStore(store: store).load() == moves)
        store.set("not json", forKey: TableMovesStore.key)
        #expect(TableMovesStore(store: store).load() == TableMoves())
    }

    @Test func offsetsAreInDesignPointsAndScaleWithTheTable() throws {
        let moves = TableMoves().putting(.spell(.silver), at: CGSize(width: -20, height: 20))
        for width in [390.0, 429] {
            let layout = SpellTable.layout(objects, width: width, moves: moves)
            let locket = try #require(layout.place(of: .spell(.silver)))
            #expect(abs(locket.center.x - (locket.home.x - 20 * layout.scale)) < 0.001)
            #expect(abs(locket.center.y - (locket.home.y + 20 * layout.scale)) < 0.001)
        }
    }

    @Test func aTableThatClosesUpTakesItsObjectsAlong() throws {
        let moves = TableMoves().putting(.spell(.lastTrip), at: CGSize(width: 0, height: -30))
        let without = objects.subtracting([.spell(.silver)])
        let full = try #require(SpellTable.layout(objects, width: 390, moves: moves).place(of: .spell(.lastTrip)))
        let closed = try #require(SpellTable.layout(without, width: 390, moves: moves).place(of: .spell(.lastTrip)))
        #expect(full.home.y - closed.home.y == SpellTable.step)
        #expect(closed.center.y == closed.home.y - 30)
    }

    @Test func thereIsRoomBelowTheLastObject() throws {
        let last = TableObject.spell(.wideWorld)
        let own = SpellTable.layout(objects, width: 390)
        let lower = SpellTable.layout(
            objects, width: 390, moves: TableMoves().putting(last, at: CGSize(width: 0, height: 250)))
        #expect(try #require(lower.place(of: last)).center.y == own.place(of: last)!.center.y + 250)
        // The page goes along, so that it still gets the light.
        #expect(lower.turns(viewport: 750).range == own.turns(viewport: 750).range + 250)
        #expect(lower.turns(viewport: 750).object(at: lower.turns(viewport: 750).range) == last)
    }

    @Test(arguments: shuffles)
    func movedObjectsStayOnTheTable(moves: TableMoves) {
        let layout = SpellTable.layout(objects, width: 390, moves: moves)
        for place in layout.places where place.rank != nil {
            #expect(place.center.x - place.size.width / 2 >= -0.001)
            #expect(place.center.x + place.size.width / 2 <= 390.001)
            #expect(place.center.y - place.size.height / 2 >= SpellTable.movedTop - 0.001)
            #expect(place.center.y + place.size.height / 2 <= layout.bounds.maxY + 0.001)
        }
    }

    @Test(arguments: shuffles, phones)
    func everyMovedObjectStillGetsItsTurnOnTheScreen(moves: TableMoves, phone: CGSize) {
        let layout = SpellTable.layout(objects, width: phone.width, moves: moves)
        let turns = layout.turns(viewport: phone.height)
        var lit: [TableObject] = []
        for offset in stride(from: 0, through: turns.range.rounded(.up), by: 1) {
            let object = turns.object(at: offset)!
            if lit.last != object { lit.append(object) }
        }
        // Each once, from the highest on the table to the lowest.
        #expect(lit == turns.turns.map(\.object))
        #expect(Set(lit) == objects)
        #expect(turns.turns.map(\.center.y) == turns.turns.map(\.center.y).sorted())
        for turn in turns.turns {
            #expect(
                turn.center.y - turn.offset >= -0.001 && turn.center.y - turn.offset <= phone.height, "\(turn.object)")
        }
    }

    @Test func anObjectGetsTheLightWhereItWasPut() {
        // The ring, carried to the top, comes before the pile.
        let moves = TableMoves().putting(.spell(.wideWorld), at: CGSize(width: 0, height: -9000))
        let turns = SpellTable.layout(objects, width: 390, moves: moves).turns(viewport: 750)
        #expect(turns.object(at: 0) == .spell(.wideWorld))
    }

    @Test func aHoldTakesTheTopmostObject() throws {
        // The locket, carried up onto the pile.
        let own = SpellTable.layout(objects, width: 390)
        let pile = try #require(own.place(of: .today)), locket = try #require(own.place(of: .spell(.silver)))
        let moves = TableMoves().putting(
            .spell(.silver),
            at: CGSize(
                width: pile.center.x - locket.center.x,
                height: pile.center.y - locket.center.y))
        let layout = SpellTable.layout(objects, width: 390, moves: moves)
        #expect(SpellTable.touch(at: pile.center, places: layout.places, lit: .today) == .object(.spell(.silver)))
        // A pile put down after it lies over it.
        let over = SpellTable.layout(objects, width: 390, moves: moves.putting(.today, at: .zero))
        #expect(SpellTable.touch(at: pile.center, places: over.places, lit: .today) == .object(.today))
        #expect(SpellTable.touch(at: CGPoint(x: 5, y: 110), places: layout.places, lit: .today) == .bare)
    }

    @Test func aHoldFollowsTheObjectsTilt() {
        let place = SpellTable.Place(
            object: .today, center: CGPoint(x: 100, y: 100), size: CGSize(width: 100, height: 20),
            tilt: 90, home: .zero, rank: nil)
        #expect(SpellTable.touch(at: CGPoint(x: 100, y: 145), places: [place], lit: .today) == .object(.today))
        #expect(SpellTable.touch(at: CGPoint(x: 145, y: 100), places: [place], lit: .today) == .bare)
        // Never less than 44 points across.
        #expect(SpellTable.touch(at: CGPoint(x: 121, y: 100), places: [place], lit: .today) == .object(.today))
    }

    @Test func theMinusStaysOnTheTable() {
        let layout = SpellTable.layout(
            objects, width: 390,
            moves: objects.reduce(TableMoves()) { $0.putting($1, at: CGSize(width: -999, height: 0)) })
        let table = CGRect(x: 0, y: 0, width: 390, height: layout.bounds.maxY)
        for place in layout.places {
            let minus = SpellTable.minusCenter(place, in: table)
            #expect(minus.x >= 22 && minus.x <= 368)
            #expect(minus.y >= 22)
        }
    }

    @Test func theTableScrollsNearItsEdgesAndFasterCloserIn() {
        func speed(_ y: CGFloat) -> CGFloat { SpellTable.scrollSpeed(finger: y, top: 60, bottom: 800) }
        #expect(speed(400) == 0)
        #expect(speed(150) == 0)
        #expect(speed(120) < 0)
        #expect(speed(70) < speed(120))
        #expect(speed(0) == -SpellTable.edgeSpeed)
        #expect(speed(780) > speed(730))
        #expect(speed(900) == SpellTable.edgeSpeed)
    }
}

struct SpellTrayTests {
    private func arrangement(hidden: Set<SpellID>) -> SpellPreferences.Arrangement {
        SpellPreferences.Arrangement(order: SpellID.activeOrder, hidden: hidden, layout: .table)
    }

    private var everything: [SpellID: SpellAvailability] {
        Dictionary(uniqueKeysWithValues: SpellID.allCases.map { ($0, SpellAvailability.available) })
    }

    @Test func theTrayHasTheHiddenAndTheUnavailableSpells() {
        var availability = everything
        availability[.silver] = .unavailable("Needs 5 favorites")
        availability[.spin] = .unavailable("Needs at least 20 photos")
        let tray = arrangement(hidden: [.passport, .spin, .goldenHour, .play]).tray(availability: availability)
        // In the saved order, without the put-away spells.
        #expect(tray.map(\.spell) == [.spin, .silver, .passport])
        #expect(tray.map(\.reason) == ["Needs at least 20 photos", "Needs 5 favorites", nil])
    }

    @Test func aSpellPutBackGoesToTheEnd() {
        let store = MovesStore()
        let preferences = SpellPreferences(store: store)
        preferences.setHidden(.colorOfYear, true)
        preferences.putBack(.colorOfYear)
        #expect(preferences.hidden.isEmpty)
        #expect(preferences.order.last == .colorOfYear)
        #expect(preferences.order.count == SpellID.activeOrder.count)
    }
}

private final class MovesStore: SpellPreferenceStore {
    private var lists: [String: [String]] = [:]
    private var strings: [String: String] = [:]

    func stringArray(forKey key: String) -> [String]? { lists[key] }
    func set(_ value: [String], forKey key: String) { lists[key] = value }
    func string(forKey key: String) -> String? { strings[key] }
    func set(_ value: String, forKey key: String) { strings[key] = value }
}

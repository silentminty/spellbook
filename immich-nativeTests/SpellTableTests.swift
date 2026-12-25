import Testing
import Foundation
import CoreGraphics
@testable import immich_native

nonisolated private let everything: Set<TableObject> = Set(
    [.today, .allPhotos] + SpellID.allCases.filter { $0 != .goldenHour && $0 != .whereItBegan }.map(TableObject.spell)
)

nonisolated private let fewSets: [Set<TableObject>] = [
    everything,
    [.today, .allPhotos],
    [.today, .allPhotos, .spell(.spin), .spell(.wideWorld)],
    [.today, .spell(.silver), .spell(.lastTrip)],
    [.today],
]

/// Visible heights of a small and a large iPhone, with their widths.
nonisolated private let phones: [CGSize] = [CGSize(width: 375, height: 647), CGSize(width: 440, height: 860)]

nonisolated private let order: [TableObject] = [
    .today, .allPhotos, .spell(.yearsAgoToday), .spell(.play), .spell(.silver), .spell(.passport),
    .spell(.peopleOverTime),
    .spell(.colorOfYear), .spell(.livePortraits), .spell(.spin), .spell(.lastTrip), .spell(.impossibleDay),
    .spell(.wideWorld),
]

struct SpellTableLayoutTests {
    @Test func everySpellWithAnObjectHasASpot() {
        #expect(everything.isSuperset(of: SpellID.activeOrder.map(TableObject.spell)))
        #expect(SpellTable.layout(everything, width: 390).places.map(\.object) == order)
    }

    @Test func atTheDesignWidthObjectsLieInTheirSpots() throws {
        let layout = SpellTable.layout(everything, width: 390)
        let box = try #require(layout.place(of: .allPhotos)), ring = try #require(layout.place(of: .spell(.wideWorld)))
        #expect(box.center == CGPoint(x: 110, y: 271 + 275))
        #expect(box.size == CGSize(width: 178, height: 148))
        #expect(box.tilt == -6)
        #expect(ring.center == CGPoint(x: 112, y: 546 + 11 * SpellTable.step))
        #expect(ring.size == CGSize(width: 176, height: 169))
    }

    @Test func theTableScalesWithTheWidth() throws {
        let layout = SpellTable.layout(everything, width: 429)
        let box = try #require(layout.place(of: .allPhotos))
        #expect(layout.scale == 1.1)
        #expect(abs(box.center.x - 110 * 1.1) < 0.001)
        #expect(abs(box.size.width - 178 * 1.1) < 0.001)
        #expect(abs(layout.bounds.maxY - SpellTable.layout(everything, width: 390).bounds.maxY * 1.1) < 0.001)
    }

    @Test func aWideScreenCentersTheTable() throws {
        let layout = SpellTable.layout(everything, width: 920)
        let pile = try #require(layout.place(of: .today))
        #expect(layout.scale == SpellTable.maxWidth / SpellTable.designWidth)
        #expect(abs(pile.center.x - 460) < 0.001)
    }

    @Test func aMissingObjectLeavesNoHole() throws {
        let full = SpellTable.layout(everything, width: 390)
        let layout = SpellTable.layout(everything.subtracting([.spell(.yearsAgoToday)]), width: 390)
        #expect(
            try #require(layout.place(of: .spell(.lastTrip))).center.y
                == full.place(of: .spell(.lastTrip))!.center.y - SpellTable.step)
        #expect(layout.place(of: .allPhotos) == full.place(of: .allPhotos))
    }

    /// Whatever is hidden, no object lies on one that is on the same side of the table.
    @Test func objectsKeepOffEachOther() {
        for hidden in order.dropFirst(2) {
            for other in order.dropFirst(2) {
                let places = SpellTable.layout(everything.subtracting([hidden, other]), width: 390).places
                for (above, below) in zip(places, places.dropFirst()) {
                    let shared =
                        min(above.center.x + above.size.width / 2, below.center.x + below.size.width / 2)
                        - max(above.center.x - above.size.width / 2, below.center.x - below.size.width / 2)
                    #expect(below.center.y - above.center.y >= SpellTable.step)
                    if shared > 40 {
                        #expect(
                            below.center.y - below.size.height / 2 >= above.center.y + above.size.height / 2 - 0.001)
                    }
                }
            }
        }
    }

    /// Visible heights of a small and a large iPhone on its side, with their widths.
    @Test(arguments: [CGSize(width: 667, height: 354), CGSize(width: 956, height: 419)])
    func onItsSideEveryObjectGetsATurnOnTheScreen(phone: CGSize) throws {
        let limit = SpellTable.width(fitting: phone.height, nameRoom: 40)
        let layout = SpellTable.layout(everything, width: phone.width, limit: limit)
        #expect(limit <= SpellTable.maxWidth)
        #expect(layout.bounds.midX == phone.width / 2)
        // The pile and its name are on the screen when Home opens.
        let pile = try #require(layout.place(of: .today))
        #expect(pile.center.y + pile.size.height / 2 + 40 <= phone.height)
        for turn in layout.turns(viewport: phone.height).turns {
            let center = turn.center.y - turn.offset
            #expect(center >= 0 && center <= phone.height, "\(turn.object)")
        }
    }

    /// What the projector throws, on its 230 × 170 sheet, tilted with it.
    @Test func theProjectorsPhotoFallsBelowTheFrame() throws {
        let layout = SpellTable.layout(everything, width: 390)
        let frame = try #require(layout.place(of: .spell(.livePortraits))),
            spin = try #require(layout.place(of: .spell(.spin)))
        let unit = spin.size.width / 230, tilt = spin.tilt * .pi / 180
        let x = (-140.0 - 115) * unit, y = (25.0 - 85) * unit
        let corner = spin.center.y + x * sin(tilt) + y * cos(tilt)
        #expect(corner > frame.center.y + frame.size.height / 2)
    }

    @Test(arguments: [TableMoves(), TableMoves().putting(.spell(.wideWorld), at: CGSize(width: 0, height: 9000))])
    func theEditButtonKeepsItsDistance(moves: TableMoves) {
        for objects in fewSets {
            let layout = SpellTable.layout(objects, width: 390, moves: moves, nameRoom: 80)
            let lowest = layout.places.map { $0.center.y + $0.size.height / 2 }.max()!
            // 100 clear points between the name and the 44 point button.
            #expect(layout.editCenter - 22 - 80 - lowest == 100)
            #expect(layout.turns(viewport: 700).range + 700 - layout.editCenter >= SpellTable.footer)
        }
    }

    @Test func theTableIsNeverWiderThanItsLimit() {
        #expect(SpellTable.width(fitting: 2000, nameRoom: 40) == SpellTable.maxWidth)
        #expect(SpellTable.width(fitting: 20, nameRoom: 40) == 0)
    }
}

struct TableScrollingTests {
    private let turns = SpellTable.layout(everything, width: 390).turns(viewport: 750)

    @Test(arguments: fewSets, phones)
    func everyObjectGetsTheLightInOrder(objects: Set<TableObject>, phone: CGSize) {
        let turns = SpellTable.layout(objects, width: phone.width).turns(viewport: phone.height)
        #expect(turns.turns.map(\.object) == order.filter(objects.contains))
        #expect(turns.rests == turns.rests.sorted())
        #expect(turns.rests.first == 0 && abs(turns.rests.last! - turns.range) < 1)
        for turn in turns.turns {
            #expect(turn.offset >= 0 && turn.offset <= turns.range)
            #expect(turns.object(at: turn.offset) == turn.object)
            #expect(turns.light(on: turn.object, at: turn.offset) == 1)
        }
    }

    @Test func theLampStaysPutWhileTheTableMoves() throws {
        let first = turns.turns[1].offset, last = turns.turns[turns.turns.count - 2].offset
        for offset in stride(from: first, through: last, by: 7) {
            #expect(abs(try #require(turns.lamp(at: offset)).y - offset - 300) < 0.001)
        }
        #expect(turns.lamp(at: -80) == turns.turns.first?.center)
        #expect(turns.lamp(at: turns.range + 80) == turns.turns.last?.center)
        #expect(SpellTable.layout([], width: 390).turns(viewport: 750).lamp(at: 0) == nil)
    }

    @Test func theLightGoesWithTheDistance() {
        let turn = turns.turns[4]
        let light = stride(from: 0.0, through: 240, by: 20).map { turns.light(on: turn.object, at: turn.offset + $0) }
        #expect(light == light.sorted(by: >))
        #expect(light.first == 1 && light.last == 0)
        #expect(turns.light(on: turns.turns[5].object, at: turn.offset) == 0)
        // Halfway, two objects share it.
        let middle = (turn.offset + turns.turns[5].offset) / 2
        #expect(
            abs(turns.light(on: turn.object, at: middle) - turns.light(on: turns.turns[5].object, at: middle)) < 0.001)
    }

    @Test(arguments: [0.2, 1, 2, 2.4])
    func anOrdinarySwipeNeverSkipsAnObject(velocity: CGFloat) {
        for index in 1..<(turns.turns.count - 1) {
            let here = turns.turns[index].offset
            // Let go after 60 points, up or down the page.
            #expect(turns.rest(from: here, letGoAt: here + 60, velocity: velocity) == turns.turns[index + 1].offset)
            #expect(turns.rest(from: here, letGoAt: here - 60, velocity: -velocity) == turns.turns[index - 1].offset)
        }
        // A long drag that has passed one already goes to the one after it.
        #expect(
            turns.rest(from: turns.turns[2].offset, letGoAt: turns.turns[3].offset + 50, velocity: velocity)
                == turns.turns[4].offset)
        // One caught almost on an object goes on to the next.
        #expect(
            turns.rest(from: turns.turns[2].offset, letGoAt: turns.turns[3].offset - 5, velocity: velocity)
                == turns.turns[4].offset)
    }

    @Test func aHardFlickPassesSeveral() {
        let start = turns.turns[1].offset
        #expect(turns.rest(from: start, letGoAt: start + 100, velocity: 4) == turns.turns[6].offset)
        #expect(turns.rest(from: turns.range, letGoAt: turns.range - 100, velocity: -100) == 0)
        #expect(turns.rest(from: start, letGoAt: start + 100, velocity: 100) == turns.range)
    }

    @Test func aSlowDragGoesToTheNearestOrOneOn() {
        let turn = turns.turns[4].offset
        #expect(turns.rest(from: turn, letGoAt: turn + 10, velocity: 0) == turn)
        #expect(turns.rest(from: turn, letGoAt: turn + 40, velocity: 0) == turns.turns[5].offset)
        #expect(turns.rest(from: turn, letGoAt: turn - 40, velocity: 0) == turns.turns[3].offset)
        #expect(turns.rest(from: turn, letGoAt: turn + 200, velocity: 0) == turns.turns[5].offset)
        // Pulled past the ends of the page.
        #expect(turns.rest(from: 0, letGoAt: -30, velocity: -1) == 0)
        #expect(turns.rest(from: turns.range, letGoAt: turns.range + 30, velocity: 1) == turns.range)
    }

    @Test func theTickIsStickyBothWays() {
        let first = turns.turns[3], second = turns.turns[4]
        func lit(_ part: CGFloat, keeping object: TableObject) -> TableObject? {
            turns.object(at: first.offset + part * (second.offset - first.offset), keeping: object)
        }
        #expect(lit(0.6, keeping: first.object) == first.object)
        #expect(lit(0.7, keeping: first.object) == second.object)
        #expect(lit(0.4, keeping: second.object) == second.object)
        #expect(lit(0.3, keeping: second.object) == first.object)
        // A jump doesn't stop halfway, and an object that is gone gives the nearest.
        #expect(turns.object(at: turns.range, keeping: first.object) == turns.turns.last?.object)
        let without = SpellTable.layout(everything.subtracting([.allPhotos]), width: 390).turns(viewport: 750)
        #expect(without.object(at: 0, keeping: .allPhotos) == .today)
    }
}

struct SpellTableBoxTests {
    private func photo(_ id: String, _ day: String, image: Bool = true, trashed: Bool = false) -> Asset {
        Asset(
            id: id, fileCreatedAt: ImmichCoding.parseDate("\(day)T12:00:00Z")!, localOffsetHours: 0, isImage: image,
            ratio: 1, isFavorite: false, isTrashed: trashed)
    }

    @Test func takesTheNewestPhotoOfEachYear() {
        let library = [
            photo("video", "2026-12-01", image: false), photo("a", "2026-11-01"), photo("b", "2026-03-01"),
            photo("gone", "2025-12-30", trashed: true), photo("c", "2025-05-01"), photo("d", "2025-02-01"),
        ]
        #expect(SpellTable.boxCovers(library).map(\.id) == ["a", "c"])
    }

    @Test func manyYearsGiveTheNewestTheOldestAndOneBetween() {
        let library = (2019...2026).reversed().map { photo("y\($0)", "\($0)-06-01") }
        #expect(SpellTable.boxCovers(library).map(\.id) == ["y2026", "y2022", "y2019"])
        #expect(SpellTable.boxCovers([]).isEmpty)
    }
}

import Testing
import Foundation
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

private let rowOrder: [[TableObject]] = [
    [.today], [.allPhotos, .spell(.yearsAgoToday)], [.spell(.play), .spell(.silver)],
    [.spell(.peopleOverTime), .spell(.passport)], [.spell(.colorOfYear)], [.spell(.livePortraits), .spell(.spin)],
    [.spell(.lastTrip)], [.spell(.impossibleDay), .spell(.wideWorld)],
]

private func row(_ object: TableObject) -> Int { rowOrder.firstIndex { $0.contains(object) }! }

struct SpellTableLayoutTests {
    @Test func everySpellWithAnObjectHasASpot() {
        #expect(everything.isSuperset(of: SpellID.activeOrder.map(TableObject.spell)))
        let layout = SpellTable.layout(everything, width: 390)
        #expect(layout.places.count == everything.count)
        #expect(Set(layout.places.map(\.object)) == everything)
    }

    @Test func atTheDesignWidthObjectsLieWhereTheMockupPutsThem() throws {
        let layout = SpellTable.layout(everything, width: 390)
        let radio = try #require(layout.place(of: .spell(.play)))
        #expect(radio.center == CGPoint(x: 142, y: 855 - 54))
        #expect(radio.size == CGSize(width: 226, height: 140))
        #expect(radio.tilt == -4)
        #expect(layout.height == CGFloat(2166))
    }

    @Test func theTableScalesWithTheWidth() throws {
        let layout = SpellTable.layout(everything, width: 429)
        let box = try #require(layout.place(of: .allPhotos))
        #expect(layout.scale == 1.1)
        #expect(abs(box.center.x - 112 * 1.1) < 0.001)
        #expect(abs(box.size.width - 178 * 1.1) < 0.001)
        #expect(abs(layout.height - (2220 - 54) * 1.1) < 0.001)
    }

    @Test func aWideScreenCentersTheTable() throws {
        let layout = SpellTable.layout(everything, width: 920)
        let pile = try #require(layout.place(of: .today))
        #expect(layout.scale == SpellTable.maxWidth / SpellTable.designWidth)
        #expect(abs(pile.center.x - 460) < 0.001)
    }

    @Test func aLoneObjectOfARowLiesInTheMiddle() throws {
        for alone in [TableObject.allPhotos, .spell(.yearsAgoToday), .spell(.silver), .spell(.spin), .spell(.wideWorld)] {
            let layout = SpellTable.layout([.today, alone], width: 390)
            #expect(try #require(layout.place(of: alone)).center.x == 195)
        }
    }

    @Test func aReservedNeighborKeepsTheObjectInItsSpot() throws {
        let layout = SpellTable.layout([.today, .allPhotos], width: 390, reserving: [.spell(.yearsAgoToday)])
        #expect(try #require(layout.place(of: .allPhotos)).center.x == 112)
        #expect(layout.places.map(\.object) == [.today, .allPhotos])
    }

    @Test func anEmptyRowClosesUp() throws {
        let full = SpellTable.layout(everything, width: 390)
        // Without Echoes and By heart, everything below moves up by that row's height.
        let layout = SpellTable.layout(everything.subtracting([.spell(.play), .spell(.silver)]), width: 390)
        #expect(layout.height == full.height - (965 - 745))
        #expect(try #require(layout.place(of: .spell(.lastTrip))).center.y == full.place(of: .spell(.lastTrip))!.center.y - 220)
        #expect(layout.place(of: .allPhotos) == full.place(of: .allPhotos))
    }

    @Test func placesGoFromTheTopRowToTheBottomRow() {
        let layout = SpellTable.layout(everything, width: 390)
        let rows = layout.places.map { row($0.object) }
        #expect(rows == rows.sorted())
        #expect(layout.stops == layout.stops.sorted())
        #expect(Set(layout.stops).count == layout.stops.count)
    }

    @Test(arguments: fewSets, phones)
    func everyObjectWakesAtSomeOffsetInRowOrder(objects: Set<TableObject>, phone: CGSize) {
        let layout = SpellTable.layout(objects, width: phone.width)
        let range = layout.contentHeight(viewport: phone.height) - phone.height
        var woken: [TableObject] = []
        for offset in stride(from: 0, through: range.rounded(.up), by: 1) {
            let object = layout.awake(offset: offset, viewport: phone.height)!
            if woken.last != object { woken.append(object) }
        }
        // Each once, in the places' order, so never back up a row.
        #expect(woken == layout.places.map(\.object))
        #expect(woken.first == .today)
    }

    @Test func todayIsAwakeAboveTheTopAndTheLastObjectPastTheEnd() {
        let layout = SpellTable.layout(everything, width: 390)
        #expect(layout.awake(offset: -80, viewport: 750) == .today)
        #expect(layout.awake(offset: 100_000, viewport: 750) == layout.places.last?.object)
        #expect(SpellTable.layout([], width: 390).awake(offset: 0, viewport: 750) == nil)
    }
}

struct SpellTableBoxTests {
    private func photo(_ id: String, _ day: String, image: Bool = true, trashed: Bool = false) -> Asset {
        Asset(id: id, fileCreatedAt: ImmichCoding.parseDate("\(day)T12:00:00Z")!, localOffsetHours: 0, isImage: image,
              ratio: 1, isFavorite: false, isTrashed: trashed)
    }

    @Test func takesTheNewestPhotoOfEachYear() {
        let library = [photo("video", "2026-12-01", image: false), photo("a", "2026-11-01"), photo("b", "2026-03-01"),
                       photo("gone", "2025-12-30", trashed: true), photo("c", "2025-05-01"), photo("d", "2025-02-01")]
        #expect(SpellTable.boxCovers(library).map(\.id) == ["a", "c"])
    }

    @Test func manyYearsGiveTheNewestTheOldestAndOneBetween() {
        let library = (2019...2026).reversed().map { photo("y\($0)", "\($0)-06-01") }
        #expect(SpellTable.boxCovers(library).map(\.id) == ["y2026", "y2022", "y2019"])
        #expect(SpellTable.boxCovers([]).isEmpty)
    }
}

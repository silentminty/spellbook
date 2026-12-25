import Testing
import Foundation
import CoreGraphics
@testable import immich_native

private func day(_ iso: String) -> Date { ImmichCoding.parseDate("\(iso)T09:00:00Z")! }

private func ids(_ rows: [SpellBentoRow]) -> [SpellID] { rows.flatMap(\.spells) }

/// Every subset of the spells on offer, each spell at a random size (or its usual one).
private func forArrangements(_ body: (_ visible: [SpellID], _ sizes: [SpellID: SpellTileSize]) -> Void) {
    var random = SeededGenerator(seed: 7)
    let all = SpellID.activeOrder
    for mask in 0..<(1 << all.count) {
        let visible = all.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element).shuffled(using: &random)
        var sizes: [SpellID: SpellTileSize] = [:]
        for id in visible { sizes[id] = SpellTileSize.allCases.randomElement(using: &random) }
        body(visible, sizes)
    }
}

struct SpellBentoSizeTests {
    @Test func usualSizes() {
        #expect(SpellID.yearsAgoToday.usualSize == .large)
        for id in [SpellID.wideWorld, .impossibleDay] { #expect(id.usualSize == .wide) }
        for id in [
            SpellID.colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport,
            .goldenHour, .whereItBegan,
        ] { #expect(id.usualSize == .small) }
    }

    @Test func nothingSavedMeansTheUsualSizes() {
        let arrangement = SpellPreferences(store: SizeStore()).arrangement
        #expect(arrangement.sizes.isEmpty)
        for id in SpellID.allCases { #expect(arrangement.size(of: id) == id.usualSize) }
    }

    @Test func sizesAreSavedBySpell() {
        let prefs = SpellPreferences(store: SizeStore())
        prefs.setSize(.wide, of: .yearsAgoToday)
        prefs.setSize(.large, of: .spin)
        prefs.setSize(.small, of: .spin)
        #expect(prefs.sizes == [.yearsAgoToday: .wide, .spin: .small])
        #expect(prefs.arrangement.size(of: .spin) == .small)
        #expect(prefs.arrangement.size(of: .wideWorld) == .wide)
    }

    @Test func unknownSpellsAndSizesStaySavedButIgnored() {
        let store = SizeStore()
        store.set(#"{"a-later-spell":"wide","spin":"huge","silver":"large"}"#, forKey: SpellPreferences.sizesKey)
        let prefs = SpellPreferences(store: store)
        #expect(prefs.sizes == [.silver: .large])
        #expect(prefs.arrangement.size(of: .spin) == .small)
        prefs.setSize(.wide, of: .passport)
        #expect(
            SpellPreferences.savedSizes(store.string(forKey: SpellPreferences.sizesKey) ?? "")
                == ["a-later-spell": "wide", "spin": "huge", "silver": "large", "passport": "wide"])
    }

    @Test func hidingAndReorderingKeepSizes() {
        let prefs = SpellPreferences(store: SizeStore())
        prefs.setSize(.large, of: .spin)
        prefs.setHidden(.spin, true)
        prefs.putBack(.spin)
        prefs.setOrder(prefs.arrangement.moving(.spin, earlier: true, shown: Set(prefs.order)))
        #expect(prefs.sizes == [.spin: .large])
    }

    @Test func daysCountOneByOne() {
        #expect(SpellBento.dayNumber(today: day("2026-12-15")) - SpellBento.dayNumber(today: day("2026-12-14")) == 1)
        #expect(
            SpellBento.dayNumber(today: day("2026-12-14"))
                == SpellBento.dayNumber(today: ImmichCoding.parseDate("2026-12-14T23:59:00Z")!))
    }
}

struct SpellBentoPackTests {
    @Test func untilChangedOnlyYearsAgoTodayIsLargeWhereverItComes() {
        let rows = SpellBento.pack(visible: [.spin, .yearsAgoToday, .silver])
        #expect(rows == [.pair(.spin, .silver), .large(.yearsAgoToday)])
        #expect(
            SpellBento.pack(visible: [.impossibleDay, .yearsAgoToday, .wideWorld])
                == [.wide(.impossibleDay), .large(.yearsAgoToday), .wide(.wideWorld)])
    }

    @Test func anyNumberOfLargeTilesOrNone() {
        #expect(
            SpellBento.pack(visible: [.spin, .silver, .wideWorld], sizes: [.spin: .large, .wideWorld: .large])
                == [.large(.spin), .wide(.silver), .large(.wideWorld)])
        #expect(
            SpellBento.pack(visible: [.yearsAgoToday, .spin], sizes: [.yearsAgoToday: .small])
                == [.pair(.yearsAgoToday, .spin)])
    }

    @Test func savedSizesDecideTheRows() {
        let rows = SpellBento.pack(
            visible: [.wideWorld, .impossibleDay, .spin],
            sizes: [.wideWorld: .small, .spin: .wide, .impossibleDay: .small])
        #expect(rows == [.pair(.wideWorld, .impossibleDay), .wide(.spin)])
    }

    @Test func nextSmallIsPulledUpAcrossBiggerTiles() {
        let rows = SpellBento.pack(visible: [.peopleOverTime, .wideWorld, .yearsAgoToday, .spin, .colorOfYear])
        #expect(
            rows == [.pair(.peopleOverTime, .spin), .wide(.wideWorld), .large(.yearsAgoToday), .wide(.colorOfYear)])
    }

    @Test func loneSmallIsDrawnWideAndPairsAgainWhenItCan() {
        #expect(SpellBento.pack(visible: [.spin]) == [.wide(.spin)])
        #expect(SpellBento.pack(visible: [.spin, .silver]) == [.pair(.spin, .silver)])
    }

    @Test func emptyHasNoRows() {
        #expect(SpellBento.pack(visible: []).isEmpty)
        #expect(SpellBento.pack(visible: [], columns: 4).isEmpty)
    }

    @Test func neverDropsOrRepeats() {
        forArrangements { visible, sizes in
            let out = ids(SpellBento.pack(visible: visible, sizes: sizes))
            #expect(out.count == visible.count)
            #expect(Set(out) == Set(visible))
        }
    }
}

struct SpellBentoFourColumnTests {
    /// Columns a row occupies, to check there are no holes.
    private func columnsUsed(_ row: SpellBentoRow) -> Int {
        switch row {
        case .large, .wide, .pair: 2
        case .join(let a, let b): columnsUsed(a) + columnsUsed(b)
        case .hero(_, let beside): beside.isEmpty ? 4 : 2 + 2
        }
    }

    @Test func twoColumnsKeepThePhoneLayout() {
        let v: [SpellID] = [.colorOfYear, .peopleOverTime, .spin, .wideWorld]
        #expect(SpellBento.pack(visible: v) == SpellBento.pack(visible: v, columns: 2))
    }

    @Test func nextTilesFillTheSpaceBesideALargeOne() {
        let v: [SpellID] = [.yearsAgoToday, .peopleOverTime, .spin, .colorOfYear, .wideWorld, .impossibleDay]
        let sizes: [SpellID: SpellTileSize] = [.colorOfYear: .wide]
        #expect(
            SpellBento.pack(visible: v, sizes: sizes, columns: 4) == [
                .hero(.yearsAgoToday, beside: [.pair(.peopleOverTime, .spin), .wide(.colorOfYear)]),
                .join(.wide(.wideWorld), .wide(.impossibleDay)),
            ])
    }

    @Test func aLargeTileTakesTheUnitsAfterItWhereverItComes() {
        let v: [SpellID] = [.wideWorld, .impossibleDay, .yearsAgoToday, .spin, .silver]
        #expect(
            SpellBento.pack(visible: v, columns: 4) == [
                .join(.wide(.wideWorld), .wide(.impossibleDay)),
                .hero(.yearsAgoToday, beside: [.pair(.spin, .silver)]),
            ])
    }

    @Test func partnersAreNotFetchedFromBeyondALargeTile() {
        #expect(
            SpellBento.pack(visible: [.wideWorld, .yearsAgoToday, .impossibleDay], columns: 4)
                == [.wide(.wideWorld), .hero(.yearsAgoToday, beside: [.wide(.impossibleDay)])])
        #expect(
            SpellBento.pack(visible: [.spin, .silver, .yearsAgoToday], columns: 4)
                == [.join(.wide(.spin), .wide(.silver)), .hero(.yearsAgoToday, beside: [])])
    }

    @Test func twoLargeTilesInARowStandSideBySide() {
        let sizes: [SpellID: SpellTileSize] = [.spin: .large, .silver: .large]
        #expect(
            SpellBento.pack(visible: [.yearsAgoToday, .spin, .silver, .wideWorld], sizes: sizes, columns: 4)
                == [.join(.large(.yearsAgoToday), .large(.spin)), .hero(.silver, beside: [.wide(.wideWorld)])])
    }

    @Test func pairsPreferSameKindPartner() {
        let v: [SpellID] = [.yearsAgoToday, .colorOfYear, .impossibleDay, .wideWorld, .peopleOverTime, .spin, .play]
        #expect(
            SpellBento.pack(visible: v, columns: 4) == [
                .hero(.yearsAgoToday, beside: [.pair(.colorOfYear, .peopleOverTime), .wide(.impossibleDay)]),
                .join(.wide(.wideWorld), .pair(.spin, .play)),
            ])
    }

    @Test func loneUnitsSpanOrSplit() {
        #expect(
            SpellBento.pack(visible: [.yearsAgoToday, .wideWorld], columns: 4)
                == [.hero(.yearsAgoToday, beside: [.wide(.wideWorld)])])
        #expect(SpellBento.pack(visible: [.yearsAgoToday], columns: 4) == [.hero(.yearsAgoToday, beside: [])])
        #expect(
            SpellBento.pack(
                visible: [.wideWorld, .impossibleDay, .colorOfYear],
                sizes: [.colorOfYear: .wide], columns: 4)
                == [.join(.wide(.wideWorld), .wide(.impossibleDay)), .wide(.colorOfYear)])
    }

    @Test func neverDropsRepeatsOrLeavesHoles() {
        forArrangements { visible, sizes in
            let rows = SpellBento.pack(visible: visible, sizes: sizes, columns: 4)
            let out = ids(rows)
            #expect(out.count == visible.count)
            #expect(Set(out) == Set(visible))
            for row in rows {
                switch row {
                case .hero(_, let beside):
                    #expect(beside.count <= 2)
                    #expect(
                        beside.allSatisfy {
                            if case .wide = $0 { true } else if case .pair = $0 { true } else { false }
                        })
                case .join(let a, let b): #expect(columnsUsed(a) + columnsUsed(b) == 4)
                case .wide: break  // a lone wide spans all four columns
                case .large, .pair: Issue.record("unexpected full-width row \(row) on four columns")
                }
            }
        }
    }
}

struct SpellBentoFrameTests {
    @Test func tilesAreAsTallAsTheirSize() {
        let frames = SpellBento.frames(
            SpellBento.pack(visible: [.yearsAgoToday, .spin, .silver, .wideWorld]), width: 360)
        #expect(frames[.yearsAgoToday] == CGRect(x: 0, y: 0, width: 360, height: 204))
        #expect(frames[.spin] == CGRect(x: 0, y: 216, width: 174, height: 160))
        #expect(frames[.silver] == CGRect(x: 186, y: 216, width: 174, height: 160))
        #expect(frames[.wideWorld] == CGRect(x: 0, y: 388, width: 360, height: 104))
    }

    @Test func aWideLivePortraitsTileIsTall() {
        let frames = SpellBento.frames([.wide(.livePortraits)], width: 360)
        #expect(frames[.livePortraits]?.height == 204)
    }

    @Test func unitsBesideALargeTileShareItsHeight() {
        let frames = SpellBento.frames([.hero(.yearsAgoToday, beside: [.wide(.wideWorld)])], width: 732)
        #expect(frames[.yearsAgoToday] == CGRect(x: 0, y: 0, width: 360, height: 204))
        #expect(frames[.wideWorld] == CGRect(x: 372, y: 0, width: 360, height: 204))
    }

    @Test(arguments: [2, 4]) func everyTileHasARoomOfItsOwn(columns: Int) {
        forArrangements { visible, sizes in
            let frames = SpellBento.frames(
                SpellBento.pack(visible: visible, sizes: sizes, columns: columns), width: 744)
            #expect(frames.count == visible.count)
            let all = Array(frames.values)
            for (i, a) in all.enumerated() {
                #expect(a.minX >= 0 && a.maxX <= 744.001 && a.width > 0 && a.height > 0)
                for b in all.dropFirst(i + 1) { #expect(a.insetBy(dx: 0.5, dy: 0.5).intersects(b) == false) }
            }
        }
    }
}

struct SpellBentoEditingTests {
    @Test func tilesAreDrawnAtTheSizeOfTheirRow() {
        // The second small has no partner, so it is drawn wide.
        let rows = SpellBento.pack(visible: [.yearsAgoToday, .spin, .silver, .passport, .wideWorld])
        #expect(
            SpellBento.drawnSizes(rows)
                == [.yearsAgoToday: .large, .spin: .small, .silver: .small, .passport: .wide, .wideWorld: .wide])
    }

    @Test func drawnSizesReachIntoTheFourColumnRows() {
        let visible: [SpellID] = [.yearsAgoToday, .spin, .silver, .wideWorld, .passport, .lastTrip, .impossibleDay]
        let sizes = SpellBento.drawnSizes(SpellBento.pack(visible: visible, columns: 4))
        #expect(Set(sizes.keys) == Set(visible))
        #expect(sizes[.yearsAgoToday] == .large)
        #expect(sizes[.spin] == .small)
        #expect(sizes[.wideWorld] == .wide)
    }

    @Test func theResizeHandleStepsThroughTheSizes() {
        func size(_ from: SpellTileSize, _ x: CGFloat, _ y: CGFloat) -> SpellTileSize {
            SpellBento.resized(from, by: CGSize(width: x, height: y))
        }
        #expect(size(.small, 0, 0) == .small)
        #expect(size(.small, 29, 0) == .small)
        #expect(size(.small, 40, 0) == .wide)
        #expect(size(.small, 0, 120) == .large)
        #expect(size(.small, 70, 60) == .large)
        #expect(size(.wide, 0, 60) == .large)
        #expect(size(.wide, -60, 0) == .small)
        #expect(size(.large, -30, -40) == .wide)
        #expect(size(.large, -200, -200) == .small)
        #expect(size(.large, 200, 200) == .large)
        // Sideways one way and up the other cancel out.
        #expect(size(.wide, 100, -100) == .wide)
    }
}

struct SpellBentoDragTests {
    private let order: [SpellID] = [.yearsAgoToday, .spin, .silver, .wideWorld, .impossibleDay]

    private func drag(
        _ spell: SpellID, to point: CGPoint, order: [SpellID]? = nil, shown: Set<SpellID>? = nil,
        sizes: [SpellID: SpellTileSize] = [:], columns: Int = 2, width: CGFloat = 360
    ) -> [SpellID] {
        let order = order ?? self.order
        return SpellBento.dragging(
            spell, to: point, order: order, shown: shown ?? Set(order), sizes: sizes,
            columns: columns, width: width)
    }

    // Large 0–204, the pair 216–376, then wide tiles at 388–492 and 504–608.

    @Test func nothingMovesWhileTheFingerStaysOnTheTile() {
        #expect(drag(.spin, to: CGPoint(x: 80, y: 300)) == order)
        #expect(drag(.wideWorld, to: CGPoint(x: 350, y: 400)) == order)
    }

    @Test func aSmallTileChangesSidesWithItsPartner() {
        #expect(
            drag(.spin, to: CGPoint(x: 280, y: 300)) == [.yearsAgoToday, .silver, .spin, .wideWorld, .impossibleDay])
    }

    @Test func aTileGoesWhereTheFingerIs() {
        #expect(
            drag(.impossibleDay, to: CGPoint(x: 180, y: 100))
                == [.impossibleDay, .yearsAgoToday, .spin, .silver, .wideWorld])
        #expect(
            drag(.wideWorld, to: CGPoint(x: 180, y: 560))
                == [.yearsAgoToday, .spin, .silver, .impossibleDay, .wideWorld])
    }

    @Test func aboveTheDeckIsFirstAndBelowItLast() {
        #expect(drag(.wideWorld, to: CGPoint(x: 180, y: -40)).first == .wideWorld)
        #expect(drag(.yearsAgoToday, to: CGPoint(x: 180, y: 2000)).last == .yearsAgoToday)
    }

    @Test func aGapMovesNothing() {
        #expect(drag(.wideWorld, to: CGPoint(x: 180, y: 210)) == order)
    }

    @Test func spellsNotOnHomeKeepTheirPlaces() {
        let order: [SpellID] = [.yearsAgoToday, .passport, .wideWorld, .colorOfYear, .impossibleDay]
        let shown: Set<SpellID> = [.yearsAgoToday, .wideWorld, .impossibleDay]
        #expect(
            drag(.impossibleDay, to: CGPoint(x: 180, y: 100), order: order, shown: shown)
                == [.impossibleDay, .yearsAgoToday, .passport, .wideWorld, .colorOfYear])
        #expect(
            drag(.yearsAgoToday, to: CGPoint(x: 180, y: 2000), order: order, shown: shown)
                == [.passport, .wideWorld, .colorOfYear, .impossibleDay, .yearsAgoToday])
        #expect(drag(.passport, to: CGPoint(x: 180, y: 100), order: order, shown: shown) == order)
    }

    @Test(arguments: [2, 4]) func whatShowsIsKeptAndItNeverJumpsBack(columns: Int) {
        var random = SeededGenerator(seed: 11)
        let width: CGFloat = columns == 4 ? 744 : 360
        for _ in 0..<1500 {
            let order = Array(
                SpellID.activeOrder.shuffled(using: &random).prefix(Int.random(in: 1...10, using: &random)))
            var sizes: [SpellID: SpellTileSize] = [:]
            for id in order { sizes[id] = SpellTileSize.allCases.randomElement(using: &random) }
            let spell = order.randomElement(using: &random)!
            let point = CGPoint(
                x: CGFloat.random(in: 0..<width, using: &random),
                y: CGFloat.random(in: -50...1500, using: &random))
            let result = drag(spell, to: point, order: order, sizes: sizes, columns: columns, width: width)
            #expect(Set(result) == Set(order) && result.count == order.count)
            #expect(drag(spell, to: point, order: result, sizes: sizes, columns: columns, width: width) == result)
            let frames = SpellBento.frames(
                SpellBento.pack(visible: result, sizes: sizes, columns: columns), width: width)
            let bottom = frames.values.map(\.maxY).max() ?? 0
            if result != order, point.y >= 0, point.y <= bottom { #expect(frames[spell]!.contains(point)) }
        }
    }
}

private final class SizeStore: SpellPreferenceStore {
    private var values: [String: Any] = [:]
    func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    func set(_ value: [String], forKey key: String) { values[key] = value }
    func string(forKey key: String) -> String? { values[key] as? String }
    func set(_ value: String, forKey key: String) { values[key] = value }
}

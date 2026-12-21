import Testing
import Foundation
import CoreGraphics
@testable import immich_native

private func asset(_ id: String, _ utc: String) -> Asset {
    Asset(id: id, fileCreatedAt: ImmichCoding.parseDate(utc)!, localOffsetHours: 0, isImage: true, ratio: 1,
          isFavorite: false, isTrashed: false)
}

private func bucket(_ id: String, _ assets: [Asset]?, count: Int? = nil) -> TimelineBucket {
    let b = TimelineBucket(id: id, date: LocalClock.startOfMonth(ImmichCoding.parseDate(id)!), count: count ?? assets?.count ?? 0)
    b.assets = assets
    return b
}

private func twoMonths() -> [TimelineBucket] {
    [bucket("2026-02-01T00:00:00.000Z", (1...7).map { asset("f\($0)", "2026-02-0\($0 % 3 + 1)T10:00:00.000Z") }),
     bucket("2026-01-01T00:00:00.000Z", (1...3).map { asset("j\($0)", "2026-01-1\($0)T10:00:00.000Z") })]
}

struct GridLayoutTests {
    @Test func monthsChunkIntoRowsWithAHeaderEach() {
        let l = GridLayout.build(twoMonths(), level: .months, columns: 5)
        // header + 2 rows (5 + 2), header + 1 row
        #expect(l.rows.count == 5)
        #expect(l.bucketRanges["2026-02-01T00:00:00.000Z"] == 0..<3)
        #expect(l.bucketRanges["2026-01-01T00:00:00.000Z"] == 3..<5)
        #expect(l.bucketAnchors["2026-01-01T00:00:00.000Z"] == "M2026-01-01T00:00:00.000Z")
        #expect(l.rowIndex[l.rows[4].id] == 4)
    }

    @Test func yearsAnchorOnThePrecedingRow() {
        let l = GridLayout.build(twoMonths(), level: .years, columns: 14)
        // One year header, then a tile row per bucket.
        #expect(l.rows.count == 3)
        #expect(l.bucketAnchors["2026-02-01T00:00:00.000Z"] == "Y2026")
        #expect(l.bucketAnchors["2026-01-01T00:00:00.000Z"] == l.rows[1].id)
    }

    @Test func sectionsJoinAssetsAcrossBuckets() {
        let l = GridLayout.build(twoMonths(), level: .years, columns: 14)
        #expect(l.assetIDs(inSection: "y2026")?.count == 10)
        #expect(l.assetIDs(inSection: "y1999") == nil)
    }

    @Test func unloadedBucketsGetPlaceholders() {
        let l = GridLayout.build([bucket("2026-02-01T00:00:00.000Z", nil, count: 7)], level: .months, columns: 5)
        #expect(l.rows.count == 3)
        if case .placeholder(let n) = l.rows[2].kind { #expect(n == 2) } else { Issue.record("expected a placeholder") }
    }

    @Test func cacheReusesUnchangedBucketsAndRebuildsChangedOnes() {
        let buckets = twoMonths()
        let cache = LayoutCache()
        let first = GridLayout.build(buckets, level: .months, columns: 5, cache: cache)
        // Same data: identical rows.
        #expect(GridLayout.build(buckets, level: .months, columns: 5, cache: cache).rows == first.rows)
        // One bucket changes: only its rows differ.
        buckets[1].assets = buckets[1].assets! + [asset("j9", "2026-01-20T10:00:00.000Z")]
        buckets[1].count = 4
        let second = GridLayout.build(buckets, level: .months, columns: 5, cache: cache)
        #expect(second.rows[0..<3] == first.rows[0..<3])
        #expect(second.rows.last?.assets.count == 4)
        // A different column count never reuses rows.
        #expect(GridLayout.build(buckets, level: .months, columns: 3, cache: cache).rows.count != second.rows.count)
    }

    @Test func daysSplitOnTheLocalDay() {
        let b = bucket("2026-02-01T00:00:00.000Z", [asset("a", "2026-02-01T10:00:00.000Z"), asset("b", "2026-02-01T12:00:00.000Z"),
                                                    asset("c", "2026-02-02T09:00:00.000Z")])
        let l = GridLayout.build([b], level: .days, columns: 3)
        // two day headers, one tile row each
        #expect(l.rows.count == 4)
        #expect(l.rows[0].section == "d20260201")
        #expect(l.assetIDs(inSection: "d20260201") == ["a", "b"])
    }
}

struct PrefetchWindowTests {
    private func rows(_ n: Int, per: Int = 2) -> (Int) -> [String] { { r in (0..<per).map { "r\(r)-\($0)" } } }

    @Test func nearestFirstAndAheadOfTheScroll() {
        let ids = PrefetchWindow.ids(rowCount: 100, center: 50, reach: 4, limit: 100, forward: true, assetIDs: rows(100), skip: { _ in false })
        // ahead 51, 52 (+ behind 51 at d=2 → row 49), 53, 54 (+ behind 48)
        #expect(ids.map { $0.split(separator: "-")[0] } == ["r51", "r51", "r52", "r52", "r49", "r49", "r53", "r53", "r54", "r54", "r48", "r48"])
    }

    @Test func scrollingUpLooksUp() {
        let ids = PrefetchWindow.ids(rowCount: 100, center: 50, reach: 2, limit: 100, forward: false, assetIDs: rows(100), skip: { _ in false })
        #expect(ids.first == "r49-0")
    }

    @Test func respectsTheLimitAndSkipsCachedAndEdges() {
        let limited = PrefetchWindow.ids(rowCount: 100, center: 50, reach: 10, limit: 3, forward: true, assetIDs: rows(100), skip: { _ in false })
        #expect(limited.count == 3)
        let skipping = PrefetchWindow.ids(rowCount: 100, center: 50, reach: 2, limit: 100, forward: true, assetIDs: rows(100), skip: { $0.hasPrefix("r51") })
        #expect(!skipping.contains { $0.hasPrefix("r51") })
        let edge = PrefetchWindow.ids(rowCount: 3, center: 2, reach: 5, limit: 100, forward: true, assetIDs: rows(3), skip: { _ in false })
        #expect(Set(edge.map { String($0.split(separator: "-")[0]) }) == ["r1", "r0"])
    }

    @Test func emptyInputsGiveNothing() {
        #expect(PrefetchWindow.ids(rowCount: 0, center: 0, reach: 5, limit: 10, forward: true, assetIDs: rows(0), skip: { _ in false }).isEmpty)
        #expect(PrefetchWindow.ids(rowCount: 10, center: 0, reach: 0, limit: 10, forward: true, assetIDs: rows(10), skip: { _ in false }).isEmpty)
    }
}

struct MosaicLayoutTests {
    private func month(_ id: String, images: Int, videos: Int = 0, loaded: Bool = true, count: Int? = nil) -> TimelineBucket {
        let day = String(id.prefix(7))
        var assets = (0..<images).map { asset("\(day)-i\($0)", "\(day)-10T10:00:00.000Z") }
        assets += (0..<videos).map { i in
            var a = asset("\(day)-v\(i)", "\(day)-11T10:00:00.000Z"); a.isImage = false; return a
        }
        return bucket(id, loaded ? assets : nil, count: count ?? (images + videos))
    }

    @Test func monthsStartWithAWordHeaderAndAHeroBlock() {
        // 4 columns: the hero has 4 tiles beside it, then 12 - 1 - 4 = 7 photos in rows of 4.
        let l = GridLayout.build([month("2026-02-01T00:00:00.000Z", images: 12)], level: .months, columns: 4, mosaic: true)
        #expect(l.rows.count == 4)
        if case .mosaicHeader(_, let count, let first) = l.rows[0].kind { #expect(count == 12 && first) } else { Issue.record("expected a header") }
        guard case .heroBlock(let picks, let tiles, let leading, let columns, _) = l.rows[1].kind else { Issue.record("expected a hero block"); return }
        #expect(picks.count == 3 && tiles.count == 4 && columns == 4)
        #expect(leading)   // February: even months lead
        #expect(l.rows[2].assets.count == 4 && l.rows[3].assets.count == 3)
    }

    @Test func theFirstPickLeavesTheFlowButTheOthersStay() {
        let l = GridLayout.build([month("2026-03-01T00:00:00.000Z", images: 20)], level: .months, columns: 4, mosaic: true)
        guard case .heroBlock(let picks, _, let leading, _, _) = l.rows[1].kind else { Issue.record("expected a hero block"); return }
        #expect(!leading)   // March: odd months trail
        let flow = l.rows.dropFirst(1).flatMap { row -> [Asset] in
            if case .heroBlock(_, let tiles, _, _, _) = row.kind { return tiles }
            return row.assets
        }.map(\.id)
        #expect(!flow.contains(picks[0].id))
        #expect(flow.contains(picks[1].id) && flow.contains(picks[2].id))
        #expect(flow.count == 19)
        // Select all still reaches every photo, the first pick included.
        #expect(l.assetIDs(inSection: "m2026-03-01T00:00:00.000Z")?.count == 20)
        #expect(l.rowID(containing: picks[0].id) == l.rows[1].id)
    }

    @Test func onlyTheNewestMonthHasTheJumpHint() {
        let l = GridLayout.build([month("2026-02-01T00:00:00.000Z", images: 6), month("2026-01-01T00:00:00.000Z", images: 6)],
                                 level: .months, columns: 4, mosaic: true, cache: LayoutCache())
        let firsts = l.rows.compactMap { row -> Bool? in
            if case .mosaicHeader(_, _, let first) = row.kind { return first }
            return nil
        }
        #expect(firsts == [true, false])
    }

    @Test func aMonthOfVideosHasNoHero() {
        let l = GridLayout.build([month("2026-02-01T00:00:00.000Z", images: 0, videos: 6)], level: .months, columns: 4, mosaic: true)
        #expect(l.rows.count == 3)   // header + 4 + 2
        #expect(!l.rows.contains { if case .heroBlock = $0.kind { true } else { false } })
    }

    @Test func placeholdersMatchTheLoadedHeight() {
        // 30 photos: hero block (2 rows) + (30 - 1 - 4) = 25 → 7 rows of 4.
        let loaded = GridLayout.build([month("2026-02-01T00:00:00.000Z", images: 30)], level: .months, columns: 4, mosaic: true)
        let pending = GridLayout.build([month("2026-02-01T00:00:00.000Z", images: 30, loaded: false)], level: .months, columns: 4, mosaic: true)
        // The loaded hero block is one row two tiles tall: two placeholder rows stand in for it.
        #expect(pending.rows.count == loaded.rows.count + 1)
        if case .placeholder(let n) = pending.rows[1].kind { #expect(n == 4) } else { Issue.record("expected a placeholder") }
    }

    @Test func mosaicAndPlainLayoutsNeverShareCachedRows() {
        let buckets = [month("2026-02-01T00:00:00.000Z", images: 12)]
        let cache = LayoutCache()
        let plain = GridLayout.build(buckets, level: .months, columns: 4, cache: cache)
        let mosaic = GridLayout.build(buckets, level: .months, columns: 4, mosaic: true, cache: cache)
        #expect(plain.rows != mosaic.rows)
        if case .monthHeader = plain.rows[0].kind {} else { Issue.record("plain layout keeps month headers") }
    }

    @Test func tilesAndColumnsPerLevel() {
        #expect(ZoomLevel.months.columns(regular: false) == 4 && ZoomLevel.months.columns(regular: true) == 8)
        #expect(ZoomLevel.days.columns(regular: false) == 3 && ZoomLevel.days.columns(regular: true) == 6)
        #expect(ZoomLevel.years.columns(regular: false) == 14 && ZoomLevel.years.columns(regular: true) == 24)
        #expect(ZoomLevel.months.spacing == 3 && ZoomLevel.months.tileRadius == 4)
    }

    @Test func heroBlockHitTesting() {
        let picks = (0..<3).map { asset("p\($0)", "2026-02-01T10:00:00.000Z") }
        let tiles = (0..<4).map { asset("t\($0)", "2026-02-02T10:00:00.000Z") }
        func hit(_ x: CGFloat, _ y: CGFloat, leading: Bool) -> String? {
            HeroBlockGeometry.asset(x: x, y: y, tile: 80, spacing: 3, columns: 4, heroLeading: leading, picks: picks, tiles: tiles)?.id
        }
        // Hero 163 pt wide on the leading side; tiles at 166...246 and 249...329.
        #expect(hit(10, 100, leading: true) == "p0")
        #expect(hit(170, 10, leading: true) == "t0" && hit(260, 10, leading: true) == "t1")
        #expect(hit(170, 100, leading: true) == "t2" && hit(260, 100, leading: true) == "t3")
        #expect(hit(247.5, 10, leading: true) == nil)   // the gap between two tiles
        // Trailing hero: tiles first, then the hero from x = 166.
        #expect(hit(10, 10, leading: false) == "t0" && hit(90, 100, leading: false) == "t3")
        #expect(hit(200, 100, leading: false) == "p0")
    }

    @Test func parallaxIsClampedAndAlternates() {
        #expect(MosaicParallax.shift(minY: 100, direction: 1) == 15)
        #expect(MosaicParallax.shift(minY: 100, direction: -1) == 7.5)   // half speed, same way
        #expect(MosaicParallax.shift(minY: 5000, direction: 1) == 60)
        #expect(MosaicParallax.shift(minY: -5000, direction: 1) == 0)     // never past the leading edge
        #expect(MosaicParallax.shift(minY: -5000, direction: -1) == 0)
    }
}

struct HeroClockTests {
    @Test func onlyTheTwoHeroesNearestTheCenterAnimate() {
        let c = HeroClock()
        for (id, y) in [("a", 100.0), ("b", 380.0), ("c", 450.0), ("d", 1200.0), ("e", -50.0)] {
            c.appeared(id, picks: 3)
            c.moved(id, midY: y)
        }
        #expect(c.animating(viewportHeight: 800) == ["b", "c"])   // d and e are off screen
    }

    @Test func heroesWithOnePickAreLeftAlone() {
        let c = HeroClock()
        c.appeared("a", picks: 1); c.moved("a", midY: 400)
        #expect(c.animating(viewportHeight: 800).isEmpty)
    }

    @Test func advanceCyclesThroughThePicksAndResetGoesBack() {
        let c = HeroClock()
        c.appeared("a", picks: 3); c.moved("a", midY: 400)
        #expect(c.index("a", picks: 3) == 0)
        c.advance(["a"]); #expect(c.index("a", picks: 3) == 1)
        c.advance(["a"]); c.advance(["a"]); #expect(c.index("a", picks: 3) == 0)
        c.advance(["a"])
        c.reset()
        #expect(c.index("a", picks: 3) == 0)
    }

    @Test func aHeroThatLeftIsNotAdvanced() {
        let c = HeroClock()
        c.appeared("a", picks: 3); c.moved("a", midY: 400)
        c.gone("a")
        #expect(c.animating(viewportHeight: 800).isEmpty)
        c.advance(["a"])
        #expect(c.index("a", picks: 3) == 0)
    }
}

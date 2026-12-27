import Testing
import Foundation
import CoreGraphics
@testable import immich_native

private func asset(_ id: String, _ utc: String) -> Asset {
    Asset(
        id: id, fileCreatedAt: ImmichCoding.parseDate(utc)!, localOffsetHours: 0, isImage: true, ratio: 1,
        isFavorite: false, isTrashed: false)
}

private func bucket(_ id: String, _ assets: [Asset]?, count: Int? = nil) -> TimelineBucket {
    let b = TimelineBucket(
        id: id, date: LocalClock.startOfMonth(ImmichCoding.parseDate(id)!), count: count ?? assets?.count ?? 0)
    b.assets = assets
    return b
}

private func twoMonths() -> [TimelineBucket] {
    [
        bucket("2026-02-01T00:00:00.000Z", (1...7).map { asset("f\($0)", "2026-02-0\($0 % 3 + 1)T10:00:00.000Z") }),
        bucket("2026-01-01T00:00:00.000Z", (1...3).map { asset("j\($0)", "2026-01-1\($0)T10:00:00.000Z") }),
    ]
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
        let b = bucket(
            "2026-02-01T00:00:00.000Z",
            [
                asset("a", "2026-02-01T10:00:00.000Z"), asset("b", "2026-02-01T12:00:00.000Z"),
                asset("c", "2026-02-02T09:00:00.000Z"),
            ])
        let l = GridLayout.build([b], level: .days, columns: 3)
        // two day headers, one tile row each
        #expect(l.rows.count == 4)
        #expect(l.rows[0].section == "d20260201")
        #expect(l.assetIDs(inSection: "d20260201") == ["a", "b"])
    }
}

struct PrefetchWindowTests {
    @Test func plainGridKeepsToItsRowsAndItsShortLastRow() {
        let ids = (0..<8).map(String.init)
        let ahead = PrefetchWindow.ids(
            itemIDs: ids, columns: 3, center: 0, reach: 10, limit: 60, forward: true, skip: { $0 == "4" })
        #expect(ahead == ["3", "5", "6", "7"])
        let none = PrefetchWindow.ids(
            itemIDs: [], columns: 3, center: 0, reach: 10, limit: 60, forward: true, skip: { _ in false })
        #expect(none.isEmpty)
    }

    private func rows(_ n: Int, per: Int = 2) -> (Int) -> [String] { { r in (0..<per).map { "r\(r)-\($0)" } } }

    @Test func nearestFirstAndAheadOfTheScroll() {
        let ids = PrefetchWindow.ids(
            rowCount: 100, center: 50, reach: 4, limit: 100, forward: true, assetIDs: rows(100), skip: { _ in false })
        // ahead 51, 52 (+ behind 51 at d=2 → row 49), 53, 54 (+ behind 48)
        #expect(
            ids.map { $0.split(separator: "-")[0] } == [
                "r51", "r51", "r52", "r52", "r49", "r49", "r53", "r53", "r54", "r54", "r48", "r48",
            ])
    }

    @Test func scrollingUpLooksUp() {
        let ids = PrefetchWindow.ids(
            rowCount: 100, center: 50, reach: 2, limit: 100, forward: false, assetIDs: rows(100), skip: { _ in false })
        #expect(ids.first == "r49-0")
    }

    @Test func respectsTheLimitAndSkipsCachedAndEdges() {
        let limited = PrefetchWindow.ids(
            rowCount: 100, center: 50, reach: 10, limit: 3, forward: true, assetIDs: rows(100), skip: { _ in false })
        #expect(limited.count == 3)
        let skipping = PrefetchWindow.ids(
            rowCount: 100, center: 50, reach: 2, limit: 100, forward: true, assetIDs: rows(100),
            skip: { $0.hasPrefix("r51") })
        #expect(!skipping.contains { $0.hasPrefix("r51") })
        let edge = PrefetchWindow.ids(
            rowCount: 3, center: 2, reach: 5, limit: 100, forward: true, assetIDs: rows(3), skip: { _ in false })
        #expect(Set(edge.map { String($0.split(separator: "-")[0]) }) == ["r1", "r0"])
    }

    @Test func emptyInputsGiveNothing() {
        #expect(
            PrefetchWindow.ids(
                rowCount: 0, center: 0, reach: 5, limit: 10, forward: true, assetIDs: rows(0), skip: { _ in false }
            ).isEmpty)
        #expect(
            PrefetchWindow.ids(
                rowCount: 10, center: 0, reach: 0, limit: 10, forward: true, assetIDs: rows(10), skip: { _ in false }
            ).isEmpty)
    }
}

struct ZoomLevelTests {
    @Test func tilesAndColumnsPerLevel() {
        #expect(ZoomLevel.months.columns(regular: false) == 4 && ZoomLevel.months.columns(regular: true) == 8)
        #expect(ZoomLevel.days.columns(regular: false) == 3 && ZoomLevel.days.columns(regular: true) == 6)
        #expect(ZoomLevel.years.columns(regular: false) == 14 && ZoomLevel.years.columns(regular: true) == 24)
        #expect(ZoomLevel.months.spacing == 3 && ZoomLevel.months.tileRadius == 4)
    }
}

struct MosaicParallaxTests {
    @Test func parallaxIsClampedAndAlternates() {
        #expect(MosaicParallax.shift(minY: 100, direction: 1) == 15)
        #expect(MosaicParallax.shift(minY: 100, direction: -1) == 7.5)  // half speed, same way
        #expect(MosaicParallax.shift(minY: 5000, direction: 1) == 60)
        #expect(MosaicParallax.shift(minY: -5000, direction: 1) == 0)  // never past the leading edge
        #expect(MosaicParallax.shift(minY: -5000, direction: -1) == 0)
    }
}

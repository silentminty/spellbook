import Testing
import Foundation
@testable import immich_native

private func asset(_ id: String, image: Bool = true, fav: Bool = false, trashed: Bool = false, hash: String? = nil) -> Asset {
    Asset(id: id, fileCreatedAt: Date(timeIntervalSince1970: 1_700_000_000), localOffsetHours: 0, isImage: image, ratio: 1,
          isFavorite: fav, isTrashed: trashed, thumbhash: hash)
}

private func day(_ y: Int, _ m: Int) -> Date { LocalClock.date(year: y, month: m, day: 15) }

struct MosaicHeroTests {
    @Test func favoritesComeFirstAndOnlyImages() {
        let a = [asset("v", image: false, fav: true), asset("a"), asset("f1", fav: true), asset("b"), asset("f2", fav: true), asset("c")]
        let p = MosaicHero.picks(a).map(\.id)
        #expect(Array(p.prefix(2)) == ["f1", "f2"])
        #expect(p.count == 3)
        #expect(!p.contains("v"))
    }

    @Test func fillsWithEvenlySpreadImagesAndIsStable() {
        let a = (0..<12).map { asset("p\($0)") }
        let p = MosaicHero.picks(a).map(\.id)
        #expect(p == ["p2", "p6", "p10"])
        #expect(MosaicHero.picks(a).map(\.id) == p)
    }

    @Test func manyFavoritesAreSpreadToo() {
        let a = (0..<9).map { asset("f\($0)", fav: true) }
        #expect(MosaicHero.picks(a).map(\.id) == ["f1", "f4", "f7"])
    }

    @Test func fewOrNoImages() {
        #expect(MosaicHero.picks([]).isEmpty)
        #expect(MosaicHero.picks([asset("v", image: false)]).isEmpty)
        #expect(MosaicHero.picks([asset("t", trashed: true)]).isEmpty)
        #expect(MosaicHero.picks([asset("a"), asset("b")]).map(\.id) == ["a", "b"])
        // A favorite is never repeated by the fill.
        #expect(MosaicHero.picks([asset("a"), asset("f", fav: true)]).map(\.id) == ["f", "a"])
    }

    @Test func heroSideFollowsTheMonthNumber() {
        #expect(MosaicHero.heroLeading(month: 2))
        #expect(!MosaicHero.heroLeading(month: 3))
        #expect(MosaicHero.heroLeading(month: 12))
    }
}

struct ZoomStepTests {
    @Test func pinchOutWalksUpToTheJumpList() {
        #expect(ZoomStep.after(.out, at: .grid(.days)) == .level(.months))
        #expect(ZoomStep.after(.out, at: .grid(.months)) == .level(.years))
        #expect(ZoomStep.after(.out, at: .grid(.years)) == .jumpList)
        #expect(ZoomStep.after(.out, at: .jumpList) == nil)
    }

    @Test func pinchInWalksBack() {
        #expect(ZoomStep.after(.in, at: .jumpList) == .level(.years))
        #expect(ZoomStep.after(.in, at: .grid(.years)) == .level(.months))
        #expect(ZoomStep.after(.in, at: .grid(.months)) == .level(.days))
        #expect(ZoomStep.after(.in, at: .grid(.days)) == nil)
    }

    @Test func storedLevelsKeepTheirRawValues() {
        #expect(ZoomLevel(rawValue: 0) == .years)
        #expect(ZoomLevel(rawValue: 1) == .months)
        #expect(ZoomLevel(rawValue: 2) == .days)
    }
}

struct JumpListTests {
    // 2026: Jan 10, Mar 40 (busiest); 2024: Dec 5. 2025 has none.
    private let counts = [202601: 10, 202603: 40, 202412: 5]

    @Test func yearsRunNewestFirstWithGapsAndTwelveMonths() {
        let j = JumpList(counts: counts)
        #expect(j.years.map(\.year) == [2026, 2025, 2024])
        #expect(j.years.allSatisfy { $0.months.count == 12 })
        #expect(j.years[0].count == 50)
        #expect(j.yearsWithPhotos == 2)
        #expect(j.totalMonths == 3)
        #expect(j.busiest == 40)
    }

    @Test func enabledAndBrightness() throws {
        let j = JumpList(counts: counts)
        let mar = try #require(j.month(key: 202603))
        let jan = try #require(j.month(key: 202601))
        let feb = try #require(j.month(key: 202602))
        #expect(mar.enabled && mar.brightness == 1 && mar.displayBrightness == 1)
        #expect(jan.brightness == 0.25)
        #expect(jan.displayBrightness > JumpList.minimumBrightness)
        #expect(!feb.enabled && feb.brightness == 0 && feb.displayBrightness == 0)
    }

    @Test func landingFallsBackToTheNearestMonth() {
        let j = JumpList(counts: counts)
        #expect(j.landing(for: 202603) == 202603)
        #expect(j.landing(for: 202602) == 202603)   // tie with January goes later
        #expect(j.landing(for: 202506) == 202412)
        #expect(JumpList(counts: [:]).landing(for: 202603) == nil)
    }

    @Test func quickChipsOnlyWhenTheMonthExists() {
        let j = JumpList(counts: [202603: 4, 202503: 2, 202103: 9, 201907: 1])
        let today = day(2026, 3)
        #expect(j.target(.yearAgo, today: today) == 202503)
        #expect(j.target(.fiveYearsAgo, today: today) == 202103)
        #expect(j.target(.firstPhoto, today: today) == 201907)
        #expect(j.chips(today: today).map(\.chip) == [.yearAgo, .fiveYearsAgo, .firstPhoto])
        let later = day(2026, 4)
        #expect(j.target(.yearAgo, today: later) == nil)
        #expect(j.chips(today: later).map(\.chip) == [.firstPhoto])
        #expect(JumpList(counts: [:]).chips(today: today).isEmpty)
    }

    @Test func rowScrubMapsFractionToMonth() {
        let y = JumpList(counts: counts).years[0]
        #expect(y.month(atFraction: -1) == 1)
        #expect(y.month(atFraction: 0.5) == 7)
        #expect(y.month(atFraction: 0.999) == 12)
        #expect(y.month(atFraction: 2) == 12)
    }

    @Test func zeroCountsAreIgnored() {
        #expect(JumpList(counts: [202601: 0]).isEmpty)
    }
}

struct YearRailTests {
    private let rail = YearRail(counts: [202601: 10, 202603: 40, 202412: 5, 202401: 1, 202301: 0])

    @Test func adjacentMonthsStepThroughMonthsWithPhotos() {
        #expect(rail.adjacent(to: 202603, by: 1) == nil)        // newest month: nothing newer
        #expect(rail.adjacent(to: 202603, by: -1) == 202601)
        #expect(rail.adjacent(to: 202601, by: -1) == 202412)
        #expect(rail.adjacent(to: 202401, by: 1) == 202412)
        #expect(rail.adjacent(to: 202401, by: -1) == nil)       // the empty 2023 month is skipped; nothing older
    }

    @Test func tabsAreYearsWithPhotosNewestFirst() {
        #expect(rail.tabs == [.init(year: 2026, count: 50), .init(year: 2024, count: 6)])
    }

    @Test func positionMapsToYearAndMonthTopDown() {
        #expect(rail.slot(at: 0) == .init(year: 2026, month: 12))
        #expect(rail.slot(at: 0.49) == .init(year: 2026, month: 1))
        #expect(rail.slot(at: 0.5) == .init(year: 2024, month: 12))
        #expect(rail.slot(at: 1) == .init(year: 2024, month: 1))
        #expect(rail.slot(at: -3) == rail.slot(at: 0))
        #expect(rail.slot(at: 9) == rail.slot(at: 1))
        #expect(YearRail(counts: [:]).slot(at: 0.5) == nil)
    }

    @Test func slotsResolveToTheNearestBucket() {
        #expect(rail.bucketKey(at: 0) == 202603)       // December 2026 → March, the nearest month with photos
        #expect(rail.bucketKey(at: 0.5) == 202412)
        #expect(rail.bucketKey(at: 1) == 202401)
    }

    @Test func crossingsDriveHaptics() {
        #expect(rail.crossing(from: 0.01, to: 0.02) == .none)
        #expect(rail.crossing(from: 0.01, to: 0.06) == .month)
        #expect(rail.crossing(from: 0.45, to: 0.55) == .year)
        #expect(rail.crossing(from: 0.2, to: 0.2) == .none)
    }

    @Test func spansAndMonthPositions() throws {
        #expect(rail.span(ofYear: 2026) == 0...0.5)
        #expect(rail.span(ofYear: 2024) == 0.5...1)
        #expect(rail.span(ofYear: 2000) == nil)
        let p = try #require(rail.position(ofMonthKey: 202412))
        #expect(rail.slot(at: p) == .init(year: 2024, month: 12))
        #expect(rail.position(ofMonthKey: 199901) == nil)
    }
}

struct MonthColorsTests {
    @Test func monthsWithoutThumbhashesAreNeutral() {
        #expect(MonthColors.hexes([asset("a")]) == MonthColors.neutralHex)
        #expect(MonthColors.hexes([]) == MonthColors.neutralHex)
        #expect(MonthColors.hexes([asset("a", hash: "not base64 !!")]) == MonthColors.neutralHex)
    }

    @Test func realThumbhashesGiveTwoOrThreeColors() {
        let hash = "1QcSHQRnh493V4dIh4eXh1h4kJUI"
        let c = MonthColors.hexes((0..<30).map { asset("a\($0)", hash: hash) })
        #expect((2...3).contains(c.count))
        #expect(c.allSatisfy { $0 <= 0xFFFFFF })
        #expect(MonthColors.colors([asset("a")]).count == MonthColors.neutralHex.count)
    }

    @Test func hexRoundTripsThroughColor() {
        #expect(MonthColors.hex(of: .init(hex: 0x6B4CFF)) == 0x6B4CFF)
    }
}

struct MonthPaletteCacheTests {
    private func input(_ id: String, _ count: Int, loaded: Bool = true) -> MonthPaletteInput {
        MonthPaletteInput(id: id, count: count, assets: loaded ? [asset("x")] : nil)
    }

    @Test func computesLoadedMonthsAndSkipsUnloadedOnes() {
        let r = MonthPaletteCache.resolve([input("a", 1), input("b", 5, loaded: false)], cached: [:])
        #expect(r.colors["a"] == MonthColors.neutralHex)
        #expect(r.colors["b"] == nil)
        #expect(r.entries["a"]?.count == 1)
        #expect(r.changed)
    }

    @Test func reusesEntriesWhoseCountMatches() {
        let cached = ["a": MonthPaletteCache.Entry(count: 7, hex: [0x112233, 0x445566])]
        let same = MonthPaletteCache.resolve([input("a", 7, loaded: false)], cached: cached)
        #expect(same.colors["a"] == [0x112233, 0x445566])
        #expect(!same.changed)
        // The count moved: recompute from the loaded assets.
        let moved = MonthPaletteCache.resolve([input("a", 8)], cached: cached)
        #expect(moved.colors["a"] == MonthColors.neutralHex)
        #expect(moved.entries["a"]?.count == 8 && moved.changed)
        // The count moved and the month isn't loaded: nothing to show, and the stale entry goes.
        let stale = MonthPaletteCache.resolve([input("a", 8, loaded: false)], cached: cached)
        #expect(stale.colors["a"] == nil && stale.entries.isEmpty && stale.changed)
    }

    @Test func roundTripsThroughDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "palette-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = MonthPaletteCache(file: dir.appending(path: "_palettes.json"))
        #expect(cache.read().isEmpty)
        let entries = ["a": MonthPaletteCache.Entry(count: 3, hex: [0xFF0000, 0x00FF00])]
        cache.write(entries)
        #expect(cache.read() == entries)
    }
}

struct JumpRowStepTests {
    // 2026: Jan 10, Mar 40, Jul 3 (Feb and the rest are empty).
    private let year = JumpList(counts: [202601: 10, 202603: 40, 202607: 3]).years[0]

    @Test func stepSkipsEmptyMonthsAndStopsAtTheEnds() {
        #expect(year.step(from: 1, by: 1) == 3)
        #expect(year.step(from: 3, by: 1) == 7)
        #expect(year.step(from: 7, by: 1) == 7)    // nothing later
        #expect(year.step(from: 7, by: -1) == 3)
        #expect(year.step(from: 1, by: -1) == 1)   // nothing earlier
    }

    @Test func startMonthPrefersAMonthWithPhotos() {
        #expect(year.startMonth(preferring: 3) == 3)
        #expect(year.startMonth(preferring: 4) == 7)   // empty: the latest month with photos
        #expect(year.startMonth(preferring: nil) == 7)
        #expect(JumpList(counts: [202601: 1, 202503: 2]).years[1].startMonth(preferring: nil) == 3)
    }

    @Test func spokenValueNamesTheMonthAndCount() {
        #expect(year.spoken(month: 3) == "\(JumpList.monthName(3)), 40 photos")
        #expect(JumpList(counts: [202601: 1]).years[0].spoken(month: 1) == "\(JumpList.monthName(1)), 1 photo")
    }

    @Test func monthNamesAreClamped() {
        #expect(JumpList.monthName(0) == JumpList.monthName(1))
        #expect(JumpList.monthName(13) == JumpList.monthName(12))
    }
}

@MainActor struct MonthPaletteStoreTests {
    private func tempCache() -> MonthPaletteCache {
        MonthPaletteCache(file: FileManager.default.temporaryDirectory.appending(path: "palettes-\(UUID().uuidString).json"))
    }

    private func month(_ key: Int, id: String, count: Int, loaded: Bool) -> MonthPaletteStore.Month {
        .init(key: key, input: MonthPaletteInput(id: id, count: count, assets: loaded ? [asset("\(id)-a")] : nil))
    }

    @Test func mergeKeepsOldColorsForUnresolvedMonthsAndDropsRemovedOnes() {
        let months = [month(202603, id: "m3", count: 4, loaded: true), month(202602, id: "m2", count: 2, loaded: false)]
        let merged = MonthPaletteStore.merge(previous: [202603: [1], 202602: [2], 202601: [3]], months: months, result: ["m3": [9]])
        #expect(merged == [202603: [9], 202602: [2]])   // 202601 is gone; 202602 keeps its old color
    }

    @Test func publishesColorsOfLoadedMonthsOnly() async {
        let store = MonthPaletteStore(cache: tempCache())
        store.refresh(months: [month(202603, id: "m3", count: 1, loaded: true), month(202602, id: "m2", count: 5, loaded: false)])
        await store.settle()
        #expect(store.colors[202603] == MonthColors.neutralHex)
        #expect(store.colors[202602] == nil)
    }

    @Test func laterLaunchShowsCachedColorsBeforeAnythingLoads() async {
        let cache = tempCache()
        let first = MonthPaletteStore(cache: cache)
        first.refresh(months: [month(202603, id: "m3", count: 1, loaded: true)])
        await first.settle()

        let second = MonthPaletteStore(cache: cache)
        second.refresh(months: [month(202603, id: "m3", count: 1, loaded: false)])
        await second.settle()
        #expect(second.colors[202603] == MonthColors.neutralHex)

        // A changed count invalidates the entry, but the old color stays until the month loads again.
        second.refresh(months: [month(202603, id: "m3", count: 2, loaded: false)])
        await second.settle()
        #expect(second.colors[202603] == MonthColors.neutralHex)
    }

    @Test func monthsLeftOutOfTheInputAreDroppedFromDisk() async {
        let cache = tempCache()
        let store = MonthPaletteStore(cache: cache)
        store.refresh(months: [month(202603, id: "m3", count: 1, loaded: true), month(202602, id: "m2", count: 1, loaded: true)])
        await store.settle()
        #expect(Set(cache.read().keys) == ["m3", "m2"])
        store.refresh(months: [month(202603, id: "m3", count: 1, loaded: false)])
        await store.settle()
        #expect(Set(cache.read().keys) == ["m3"])
        #expect(store.colors.keys.sorted() == [202603])
    }

    @Test func refreshesMadeWhileRunningCollapseIntoTheLatest() async {
        let store = MonthPaletteStore(cache: tempCache())
        store.refresh(months: [month(202601, id: "a", count: 1, loaded: true)])
        store.refresh(months: [month(202602, id: "b", count: 1, loaded: true)])
        store.refresh(months: [month(202603, id: "c", count: 1, loaded: true)])
        await store.settle()
        #expect(store.colors.keys.sorted() == [202603])
    }
}

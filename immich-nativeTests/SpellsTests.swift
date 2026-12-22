import Testing
import Foundation
@testable import immich_native

private func asset(_ id: String, _ utc: String, offset: Double = 0, image: Bool = true, live: Bool = false, favorite: Bool = false, trashed: Bool = false) -> Asset {
    Asset(id: id, fileCreatedAt: ImmichCoding.parseDate(utc)!, localOffsetHours: offset, isImage: image, ratio: 1,
          livePhotoVideoId: live ? "v-\(id)" : nil, isFavorite: favorite, isTrashed: trashed)
}

private let today = ImmichCoding.parseDate("2026-12-14T09:00:00Z")!

private func dayAssets(count: Int, startingAt first: String = "2025-01-01") -> [Asset] {
    let start = ImmichCoding.parseDate("\(first)T12:00:00Z")!
    return (0..<count).map { i in
        Asset(id: "d\(i)", fileCreatedAt: start.addingTimeInterval(Double(i) * 86400), localOffsetHours: 0, isImage: true,
              ratio: 1, isFavorite: false, isTrashed: false)
    }
}

struct SpellRulesTests {
    @Test func defaultOrderCoversEverySpellOnce() {
        #expect(SpellID.defaultOrder.count == SpellID.allCases.count)
        #expect(Set(SpellID.defaultOrder) == Set(SpellID.allCases))
        #expect(SpellID.defaultOrder.first == .yearsAgoToday && SpellID.defaultOrder.last == .whereItBegan)
        #expect(SpellID.spin.rawValue == "spin" && SpellID.yearsAgoToday.rawValue == "years-ago-today")
    }

    @Test func emptyLibraryHasNothingAvailable() {
        let all = Spells.availability(assets: [], namedPeopleCount: 0, lastTrip: nil, today: today)
        let standIns: Set<SpellID> = [.silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan]
        #expect(all.count == SpellID.allCases.count)
        // The stand-in spells have no data to wait for.
        for (id, a) in all where !standIns.contains(id) {
            #expect(!a.isAvailable)
            #expect(a.reason?.isEmpty == false)
        }
        #expect(all[.peopleOverTime]?.reason == "Needs named people")
        #expect(Spells.yearsAgoToday([], today: today).isEmpty)
        #expect(Spells.colorOfYear([], today: today).count == 12)
        #expect(Spells.spinDay([]) == nil)
        #expect(Spells.livePortraits([]).isEmpty)
    }

    @Test func availableSpellsHaveNoReason() {
        let a = Spells.availability(.peopleOverTime, assets: [], namedPeopleCount: 2, lastTrip: nil, today: today)
        #expect(a.isAvailable && a.reason == nil)
    }

    @Test func noFacesOrGPSOnlyDisablesPeopleAndTrip() {
        let lib = dayAssets(count: 30)   // 2025, no faces, no GPS
        let all = Spells.availability(assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today)
        #expect(all[.peopleOverTime]?.isAvailable == false)
        #expect(all[.lastTrip]?.isAvailable == false)
        #expect(all[.spin]?.isAvailable == true)
    }

    @Test func lastTripAvailability() {
        let trip = Trip(startDay: 20260301, endDay: 20260304, name: "Tokyo", country: "JP", assetIDs: ["a"],
                        center: GeoPoint(lat: 35, lon: 139), distanceKm: 9000)
        #expect(Spells.availability(.lastTrip, assets: [], namedPeopleCount: 0, lastTrip: trip, today: today).isAvailable)
    }

    // MARK: Years ago today

    @Test func yearsAgoTodayGroupsEarlierYearsNewestFirst() {
        let lib = [
            asset("a", "2022-12-14T10:00:00Z"), asset("b", "2024-12-14T08:00:00Z"), asset("c", "2024-12-14T18:00:00Z"),
            asset("today", "2026-12-14T07:00:00Z"),      // this year: excluded
            asset("other", "2024-12-15T10:00:00Z"),      // different day
            asset("future", "2027-12-14T10:00:00Z"),     // later year: excluded
            asset("gone", "2023-12-14T10:00:00Z", trashed: true),
        ]
        let groups = Spells.yearsAgoToday(lib, today: today)
        #expect(groups.map(\.year) == [2024, 2022])
        #expect(groups[0].assets.map(\.id) == ["c", "b"])
        #expect(Spells.availability(.yearsAgoToday, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func yearsAgoTodayOnlyThisYearIsUnavailable() {
        let lib = [asset("t", "2026-12-14T07:00:00Z")]
        #expect(Spells.yearsAgoToday(lib, today: today).isEmpty)
        #expect(!Spells.availability(.yearsAgoToday, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func yearsAgoTodayFanIsACarouselThatStopsAtBothEnds() {
        typealias Fan = YearsAgoTodayNavigation.Fan
        let years = [2025, 2023, 2020, 2017, 2012]
        #expect(YearsAgoTodayNavigation.fan(years, front: nil) == Fan(newer: nil, front: 2025, older: 2023))
        #expect(YearsAgoTodayNavigation.fan(years, front: 2020) == Fan(newer: 2023, front: 2020, older: 2017))
        #expect(YearsAgoTodayNavigation.fan(years, front: 2012) == Fan(newer: 2017, front: 2012, older: nil))
        #expect(YearsAgoTodayNavigation.nextYear(years, front: 2017, step: .older) == 2012)
        #expect(YearsAgoTodayNavigation.nextYear(years, front: 2017, step: .newer) == 2020)
        #expect(YearsAgoTodayNavigation.nextYear(years, front: 2012, step: .older) == nil)
        #expect(YearsAgoTodayNavigation.nextYear(years, front: 2025, step: .newer) == nil)
        #expect(YearsAgoTodayNavigation.nextYear(years, front: nil, step: .older) == 2023)
    }

    @Test func yearsAgoTodayFanHandlesMissingYearsAndShortOrVerticalSwipes() {
        typealias Fan = YearsAgoTodayNavigation.Fan
        #expect(YearsAgoTodayNavigation.fan([], front: 2019) == Fan(newer: nil, front: nil, older: nil))
        #expect(YearsAgoTodayNavigation.fan([2025], front: 2019) == Fan(newer: nil, front: 2025, older: nil))
        #expect(YearsAgoTodayNavigation.nextYear([2025], front: 2025, step: .older) == nil)
        #expect(YearsAgoTodayNavigation.nextYear([], front: nil, step: .older) == nil)
        // Back in time is to the left: finger moving right pulls in the older year from the left; moving left, the newer.
        #expect(YearsAgoTodayNavigation.swipeStep(CGSize(width: 58, height: 12)) == .older)
        #expect(YearsAgoTodayNavigation.swipeStep(CGSize(width: -58, height: 12)) == .newer)
        #expect(YearsAgoTodayNavigation.swipeStep(CGSize(width: 58, height: 60)) == nil)
        #expect(YearsAgoTodayNavigation.swipeStep(CGSize(width: 18, height: 0)) == nil)
    }

    @Test func yearsAgoTodayPageOnlyScrollsPastItsTitleForAnExistingOlderYear() {
        let years = [2025, 2023, 2019]
        #expect(YearsAgoTodayNavigation.initialScrollYear(years, requested: 2019) == 2019)
        #expect(YearsAgoTodayNavigation.initialScrollYear(years, requested: 2025) == nil)
        #expect(YearsAgoTodayNavigation.initialScrollYear(years, requested: 2020) == nil)
        #expect(YearsAgoTodayNavigation.initialScrollYear(years, requested: nil) == nil)
        #expect(YearsAgoTodayNavigation.initialScrollYear([], requested: 2019) == nil)
    }

    @Test func yearsAgoTodayTimelineUsesTheTopYearOrDefaultsToNewest() {
        let years = [2025, 2023, 2019]
        #expect(YearsAgoTodayNavigation.timelineDate(today: today, years: years, visibleYear: 2023)
                == LocalClock.date(year: 2023, month: 12, day: 14))
        #expect(YearsAgoTodayNavigation.timelineDate(today: today, years: years, visibleYear: nil)
                == LocalClock.date(year: 2025, month: 12, day: 14))
        #expect(YearsAgoTodayNavigation.timelineDate(today: today, years: years, visibleYear: 2024)
                == LocalClock.date(year: 2025, month: 12, day: 14))
        #expect(YearsAgoTodayNavigation.timelineDate(today: today, years: [], visibleYear: 2023) == nil)
    }

    @Test func yearsAgoTodayTimelineClampsFebruary29WhenTheTargetYearIsNotLeap() {
        let leapDay = LocalClock.date(year: 2024, month: 2, day: 29)
        #expect(YearsAgoTodayNavigation.timelineDate(today: leapDay, years: [2023], visibleYear: 2023)
                == LocalClock.date(year: 2023, month: 2, day: 28))
        #expect(YearsAgoTodayNavigation.timelineDate(today: leapDay, years: [2020], visibleYear: 2020)
                == LocalClock.date(year: 2020, month: 2, day: 29))
    }

    @Test func yearsAgoTodayJumpRowsUseThePageYearsAndPhotoCounts() {
        let photos = [
            asset("a", "2021-12-14T12:00:00Z"), asset("b", "2024-12-14T09:00:00Z"),
            asset("c", "2024-12-14T13:00:00Z"), asset("other day", "2024-12-13T13:00:00Z"),
        ]
        let page = Spells.yearsAgoTodayPage(photos, today: today)
        let rows = page.sections.map(YearsAgoTodayJumpRow.init)
        #expect(rows.map(\.year) == [2024, 2021])
        #expect(rows.map(\.count) == [2, 1])
        #expect(rows.allSatisfy { $0.colors == MonthColors.neutralHex })
    }

    @Test func yearsAgoTodayUsesWallClockNotUTC() {
        // 23:30 UTC on Dec 13 at +2 is 01:30 on Dec 14 locally: counts.
        // 01:00 UTC on Dec 14 at -5 is 20:00 on Dec 13 locally: does not.
        let lib = [asset("in", "2024-12-13T23:30:00Z", offset: 2), asset("out", "2023-12-14T01:00:00Z", offset: -5)]
        let groups = Spells.yearsAgoToday(lib, today: today)
        #expect(groups.map(\.year) == [2024])
        #expect(groups.first?.assets.map(\.id) == ["in"])
    }

    @Test func yearsAgoTodayTodayIsWallClockToo() {
        let utc = ImmichCoding.parseDate("2027-01-01T00:30:00Z")!
        let localToday = LocalClock.local(fromUTC: utc, offsetHours: -1)
        let lib = [asset("a", "2025-12-31T12:00:00Z"), asset("b", "2026-01-01T12:00:00Z")]
        #expect(Spells.yearsAgoToday(lib, today: localToday).map(\.year) == [2025])
    }

    @Test func yearsAgoTodayNonLeapFebruary28IncludesLocalLeapDay() {
        let lib = [
            asset("feb28", "2025-02-28T11:00:00Z"),
            asset("feb29", "2024-02-28T23:30:00Z", offset: 2),
            asset("mar1", "2024-03-01T11:00:00Z"),
        ]
        let feb28 = LocalClock.date(year: 2026, month: 2, day: 28)
        #expect(Spells.yearsAgoToday(lib, today: feb28).flatMap(\.assets).map(\.id) == ["feb28", "feb29"])
        #expect(Spells.yearsAgoTodayPage(lib, today: feb28).assets.map(\.id) == ["feb28", "feb29"])
        #expect(Spells.availability(.yearsAgoToday, assets: [lib[1]], namedPeopleCount: 0, lastTrip: nil, today: feb28).isAvailable)
        let mar1 = LocalClock.date(year: 2026, month: 3, day: 1)
        #expect(Spells.yearsAgoToday(lib, today: mar1).flatMap(\.assets).map(\.id) == ["mar1"])
    }

    @Test func yearsAgoTodayLeapYearFebruary28And29MatchSeparately() {
        let lib = [
            asset("feb28", "2024-02-28T11:00:00Z"),
            asset("feb29", "2024-02-29T11:00:00Z"),
            asset("mar1", "2025-03-01T11:00:00Z"),
        ]
        let feb28 = LocalClock.date(year: 2028, month: 2, day: 28)
        let feb29 = LocalClock.date(year: 2028, month: 2, day: 29)
        #expect(Spells.yearsAgoToday(lib, today: feb28).flatMap(\.assets).map(\.id) == ["feb28"])
        #expect(Spells.yearsAgoToday(lib, today: feb29).flatMap(\.assets).map(\.id) == ["feb29"])
    }

    @Test func yearsAgoTodayPageReadsFromMorningToNightWithinEachYear() {
        let lib = [
            asset("morning", "2025-12-14T14:00:00Z", offset: -6, image: false),
            asset("afternoon", "2025-12-14T13:00:00Z", offset: 2, live: true),
            asset("evening", "2025-12-14T23:00:00Z"),
            asset("three-years-back", "2023-12-14T10:00:00Z"),
            asset("trashed", "2024-12-14T12:00:00Z", trashed: true),
        ]
        let page = Spells.yearsAgoTodayPage(lib, today: today)
        #expect(page.sections.map(\.year) == [2025, 2023])
        #expect(page.sections.map(\.subtitle) == ["Last year", "3 years ago"])
        #expect(page.sections.first?.assets.map(\.id) == ["morning", "afternoon", "evening"])
        #expect(page.assets.map(\.id) == ["morning", "afternoon", "evening", "three-years-back"])
    }

    @Test func yearsAgoTodayKeepsAllMatches() {
        let matches = (0..<200).map { asset("match-\($0)", "2025-12-14T10:00:00Z") }
        let groups = Spells.yearsAgoToday(matches, today: today)
        #expect(groups.first?.assets.count == matches.count)
        #expect(Spells.yearsAgoTodayPage(matches, today: today).assets.count == matches.count)
    }

    @Test func yearsAgoTodayCoverPrefersTheNewestFavoriteEvenWithoutPeopleData() {
        let oldFavorite = asset("old-favorite", "2025-12-14T08:00:00Z", favorite: true)
        let favorite = asset("favorite", "2025-12-14T10:00:00Z", favorite: true)
        let portrait = asset("portrait", "2025-12-14T12:00:00Z")
        let newest = asset("newest", "2025-12-14T14:00:00Z")
        let trashed = asset("trashed", "2025-12-14T16:00:00Z", favorite: true, trashed: true)
        let lib = [oldFavorite, portrait, trashed, newest, favorite]
        let people = [portrait.id: [PersonDTO(id: "person", name: "Maya")]]
        #expect(Spells.yearsAgoTodayCover(lib, peopleByAssetID: people)?.id == favorite.id)
        #expect(Spells.yearsAgoTodayCover(lib)?.id == favorite.id)
        #expect(Spells.yearsAgoTodayCover([portrait, trashed, newest])?.id == newest.id)
        #expect(Spells.yearsAgoTodayCover([trashed]) == nil)
        #expect(Spells.yearsAgoTodayCover([]) == nil)
    }

    @Test func yearsAgoTodayCoverPrefersNamedPeopleThenAnyPerson() {
        let named = asset("named", "2025-12-14T10:00:00Z")
        let unnamed = asset("unnamed", "2025-12-14T12:00:00Z")
        let newest = asset("newest", "2025-12-14T14:00:00Z")
        let namedPerson = PersonDTO(id: "named-person", name: "Maya")
        let unnamedPerson = PersonDTO(id: "unnamed-person", name: "")
        let people = [named.id: [unnamedPerson, namedPerson], unnamed.id: [unnamedPerson], newest.id: []]
        #expect(Spells.yearsAgoTodayCover([unnamed, newest, named], peopleByAssetID: people)?.id == named.id)
        #expect(Spells.yearsAgoTodayCover([newest, unnamed], peopleByAssetID: people)?.id == unnamed.id)
        #expect(Spells.yearsAgoTodayCover([unnamed, newest], peopleByAssetID: [:])?.id == newest.id)
        #expect(Spells.yearsAgoTodayCover([newest], peopleByAssetID: people)?.id == newest.id)
    }

    @Test func yearsAgoTodaySubtitleCountsMatchingYearsAndPhotos() {
        let lastYear = asset("last-year", "2025-12-14T10:00:00Z")
        let earlier = asset("earlier", "2022-12-14T10:00:00Z")
        let extra = asset("extra", "2022-12-14T12:00:00Z")
        let single = Spells.yearsAgoToday([lastYear], today: today)
        let multiple = Spells.yearsAgoToday([lastYear, earlier, extra], today: today)
        #expect(SpellSubtitle.yearsAgo(groups: single) == "1 year · 1 photo")
        #expect(SpellSubtitle.yearsAgo(groups: multiple) == "2 years · 3 photos")
    }

    // MARK: Color of your year

    @Test func colorOfYearGroupsCurrentYearByMonth() {
        let lib = [
            asset("jan", "2026-01-10T10:00:00Z"), asset("jan2", "2026-01-20T10:00:00Z"), asset("dec", "2026-12-01T10:00:00Z"),
            asset("old", "2025-06-10T10:00:00Z"),
            asset("gone", "2026-03-10T10:00:00Z", trashed: true),
        ]
        let g = Spells.colorOfYear(lib, today: today)
        #expect(g.map(\.month) == Array(1...12))
        #expect(g[0].assets.map(\.id) == ["jan2", "jan"])
        #expect(g[11].assets.map(\.id) == ["dec"])
        #expect(g.filter { !$0.assets.isEmpty }.count == 2)
        #expect(Spells.availability(.colorOfYear, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func colorOfYearUnavailableWithOnlyOlderYears() {
        let lib = [asset("old", "2025-06-10T10:00:00Z")]
        #expect(!Spells.availability(.colorOfYear, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func colorOfYearUsesWallClockAtYearEdges() {
        // 23:00 UTC Dec 31 2025 at +3 is Jan 1 2026 locally: this year, January.
        // 00:30 UTC Jan 1 2026 at -2 is Dec 31 2025 locally: last year.
        let lib = [asset("in", "2025-12-31T23:00:00Z", offset: 3), asset("out", "2026-01-01T00:30:00Z", offset: -2)]
        let g = Spells.colorOfYear(lib, today: today)
        #expect(g[0].assets.map(\.id) == ["in"])
        #expect(g.flatMap(\.assets).count == 1)
    }

    // MARK: Spin

    @Test func spinNeedsTwentyAssets() {
        var rng = SeededGenerator(seed: 1)
        #expect(Spells.spinDay(dayAssets(count: 19), using: &rng) == nil)
        #expect(Spells.spinDay(dayAssets(count: 20), using: &rng) != nil)
        #expect(!Spells.availability(.spin, assets: dayAssets(count: 19), namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
        #expect(Spells.availability(.spin, assets: dayAssets(count: 20), namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func spinIsSeedableAndOnlyLandsOnDaysWithPhotos() {
        // 20 photos on two far-apart days; every pick must be one of them.
        let lib = (0..<10).map { asset("x\($0)", "2020-03-05T1\($0):00:00Z") } + (0..<10).map { asset("y\($0)", "2024-09-30T1\($0):00:00Z") }
        var a = SeededGenerator(seed: 42), b = SeededGenerator(seed: 42)
        for _ in 0..<20 {
            let p = Spells.spinDay(lib, using: &a), q = Spells.spinDay(lib, using: &b)
            #expect(p == q)
            #expect([20200305, 20240930].contains(p?.dayKey ?? 0))
            #expect(p?.assets.count == 10)
        }
    }

    @Test func spinEventuallyPicksEveryDay() {
        let lib = dayAssets(count: 20)
        var rng = SeededGenerator(seed: 7)
        var seen = Set<Int>()
        for _ in 0..<500 { if let d = Spells.spinDay(lib, using: &rng) { seen.insert(d.dayKey) } }
        #expect(seen.count == 20)
    }

    @Test func spinGroupsByWallClockDay() {
        // Both are Jan 2 locally even though their UTC dates differ.
        var lib = dayAssets(count: 18, startingAt: "2021-06-01")
        lib.append(asset("e", "2022-01-01T23:00:00Z", offset: 2))
        lib.append(asset("f", "2022-01-02T10:00:00Z"))
        var rng = SeededGenerator(seed: 3)
        var found: Spells.SpinDay?
        for _ in 0..<200 { if let d = Spells.spinDay(lib, using: &rng), d.dayKey == 20220102 { found = d; break } }
        #expect(Set(found?.assets.map(\.id) ?? []) == ["e", "f"])
    }

    // MARK: Live portraits

    @Test func livePortraitsPicksNewestFour() {
        let lib = (1...6).map { asset("l\($0)", "2025-0\($0)-01T10:00:00Z", live: true) }
            + [asset("photo", "2026-01-01T10:00:00Z"), asset("video", "2026-02-01T10:00:00Z", image: false),
               asset("gone", "2026-03-01T10:00:00Z", live: true, trashed: true)]
        #expect(Spells.livePortraits(lib).map(\.id) == ["l6", "l5", "l4", "l3"])
        #expect(Spells.livePortraits(Array(lib.prefix(2))).map(\.id) == ["l2", "l1"])
        #expect(Spells.livePortraits(lib, limit: 0).isEmpty)
    }

    @Test func playAvailability() {
        func play(_ a: [Asset]) -> Bool { Spells.availability(.play, assets: a, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable }
        #expect(!play([asset("p", "2025-01-01T10:00:00Z")]))
        #expect(play([asset("v", "2025-01-01T10:00:00Z", image: false)]))
        #expect(play([asset("l", "2025-01-01T10:00:00Z", live: true)]))
        #expect(!play([asset("v", "2025-01-01T10:00:00Z", image: false, trashed: true)]))
    }
}

private final class MemoryStore: SpellPreferenceStore {
    var values: [String: [String]] = [:]
    var strings: [String: String] = [:]
    func string(forKey key: String) -> String? { strings[key] }
    func set(_ value: String, forKey key: String) { strings[key] = value }
    func stringArray(forKey key: String) -> [String]? { values[key] }
    func set(_ value: [String], forKey key: String) { values[key] = value }
}

struct SpellPreferencesTests {
    @Test func defaultsWithNothingSaved() {
        let p = SpellPreferences(store: MemoryStore())
        #expect(p.order == SpellID.defaultOrder)
        #expect(p.hidden.isEmpty)
    }

    @Test func layoutStyleDefaultsToBentoAndRoundTrips() {
        let store = MemoryStore()
        let p = SpellPreferences(store: store)
        #expect(p.layoutStyle == .bento)
        p.setLayoutStyle(.sky)
        #expect(SpellPreferences(store: store).layoutStyle == .sky)
        p.setLayoutStyle(.bento)
        #expect(SpellPreferences(store: store).layoutStyle == .bento)
        store.strings[SpellPreferences.layoutKey] = "constellation"
        #expect(SpellPreferences(store: store).layoutStyle == .bento)
    }

    @Test func savedOrderPersistsAndMergesNewSpells() {
        let store = MemoryStore()
        // An older build saved only five spells, plus an id that no longer exists.
        store.values[SpellPreferences.orderKey] = ["play", "spin", "gone-spell", "years-ago-today", "last-trip", "play"]
        let p = SpellPreferences(store: store)
        #expect(p.order == [.play, .spin, .yearsAgoToday, .lastTrip, .colorOfYear, .livePortraits, .peopleOverTime,
                            .silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan])
        p.setOrder(SpellID.defaultOrder.reversed())
        #expect(SpellPreferences(store: store).order == SpellID.defaultOrder.reversed())
    }

    @Test func savedOrderFromBeforeTheNewSpellsGetsThemAppended() {
        let store = MemoryStore()
        store.values[SpellPreferences.orderKey] = ["play", "spin", "last-trip", "years-ago-today", "color-of-year", "live-portraits", "people-over-time"]
        let order = SpellPreferences(store: store).order
        #expect(Array(order.prefix(7)) == [.play, .spin, .lastTrip, .yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime])
        #expect(Array(order.suffix(6)) == [.silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan])
    }

    @Test func standInSpellsAreAlwaysAvailableAndKeepStableIds() {
        let standIns: [SpellID] = [.silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan]
        let all = Spells.availability(assets: [], namedPeopleCount: 0, lastTrip: nil, today: Date())
        for id in standIns { #expect(all[id]?.isAvailable == true) }
        #expect(standIns.map(\.rawValue) == ["silver", "passport", "impossible-day", "wide-world", "golden-hour", "where-it-began"])
        #expect(standIns.map(\.title) == ["Silver", "Passport", "One impossible day", "Wide world", "Golden hour", "Where it began"])
    }

    @Test func renamedColorOfYearIdIsHandledLikeAnUnknownSavedId() {
        #expect(SpellID.colorOfYear.rawValue == "color-of-year")
        let store = MemoryStore()
        // A build that predates the American spelling saved the old id.
        store.values[SpellPreferences.orderKey] = ["play", "colour-of-year"]
        let p = SpellPreferences(store: store)
        #expect(p.order.first == .play)
        #expect(p.order.filter { $0 == .colorOfYear }.count == 1)
        #expect(p.order.count == SpellID.defaultOrder.count)
    }

    @Test func moveClampsAndHideRoundTrips() {
        let p = SpellPreferences(store: MemoryStore())
        p.move(.play, by: -2)
        #expect(p.order.firstIndex(of: .play) == 4)
        p.move(.yearsAgoToday, by: -1)
        #expect(p.order.first == .yearsAgoToday)
        p.move(.yearsAgoToday, by: 99)
        #expect(p.order.last == .yearsAgoToday)
        p.setHidden(.spin, true)
        #expect(p.hidden == [.spin])
        p.setHidden(.spin, false)
        #expect(p.hidden.isEmpty)
    }

    @Test func visibleSkipsHiddenAndUnavailable() {
        let p = SpellPreferences(store: MemoryStore())
        p.setHidden(.colorOfYear, true)
        let v = p.visible { $0 != .lastTrip }
        #expect(v == [.yearsAgoToday, .livePortraits, .peopleOverTime, .spin, .play,
                    .silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan])
    }

    @Test func userDefaultsStoreWorks() {
        let suite = "spell-prefs-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let p = SpellPreferences(store: d)
        p.setHidden(.play, true)
        #expect(SpellPreferences(store: d).hidden == [.play])
    }
}

// MARK: Data spells

private func located(_ id: String, day: Int, lat: Double, lon: Double, ratio: Double = 1) -> Asset {
    let t = ImmichCoding.parseDate("2026-03-01T12:00:00Z")!.addingTimeInterval(Double(day) * 86400)
    return Asset(id: id, fileCreatedAt: t, localOffsetHours: 0, isImage: true, ratio: ratio, isFavorite: false, isTrashed: false,
                 latitude: lat, longitude: lon)
}

struct DataSpellTests {
    @Test func portraitSizeKeepsTheShapeAndAreaAndCapsTheLongSide() {
        let square = Spells.portraitSize(ratio: 1, area: 3600)
        #expect(square == CGSize(width: 60, height: 60))
        let tall = Spells.portraitSize(ratio: 0.75, area: 5200)
        let wide = Spells.portraitSize(ratio: 4.0 / 3, area: 5200)
        #expect(tall.height > tall.width && wide.width > wide.height)
        #expect(abs(tall.width * tall.height - wide.width * wide.height) < 200)
        let capped = Spells.portraitSize(ratio: 2.5, area: 5200, maxSide: 50)
        #expect(max(capped.width, capped.height) <= 50)
    }

    @Test func portraitSizeSurvivesNonsenseRatios() {
        for r in [0.0, -1, .nan, .infinity, 100, 0.001] {
            let s = Spells.portraitSize(ratio: r, area: 4000)
            #expect(s.width > 0 && s.height > 0 && s.width.isFinite && s.height.isFinite)
        }
    }

    @Test func thinnedKeepsEndsAndSpreadsEvenly() {
        let items = Array(0..<100)
        let t = Spells.thinned(items, max: 5)
        #expect(t.count == 5 && t.first == 0 && t.last == 99)
        #expect(Spells.thinned([1, 2, 3], max: 5) == [1, 2, 3])
        #expect(Spells.thinned(items, max: 1) == [0])
        #expect(Spells.thinned(items, max: 0).isEmpty)
    }

    @Test func tripAssetsDropUnlocatedTrashedAndSortOldestFirst() {
        let a = located("a", day: 2, lat: 1, lon: 1), b = located("b", day: 1, lat: 2, lon: 2)
        var gone = located("c", day: 3, lat: 3, lon: 3); gone.isTrashed = true
        let none = asset("d", "2026-03-02T00:00:00Z")
        let nullIsland = located("e", day: 4, lat: 0, lon: 0)
        #expect(Spells.tripAssets([a, b, gone, none, nullIsland]).map(\.id) == ["b", "a"])
    }

    @Test func tripPhotosAreInsideTheRouteAndUnique() {
        let geo = (0..<8).map { located("p\($0)", day: $0, lat: Double($0), lon: Double($0)) }
        #expect(Spells.tripPhotos(geo).map(\.id) == ["p2", "p4", "p6"])
        #expect(Spells.tripPhotos([geo[0]]).map(\.id) == ["p0"])
        #expect(Spells.tripPhotos([]).isEmpty)
        #expect(Spells.tripPhotos(geo, count: 0).isEmpty)
    }

    @Test func routeStaysInsideTheRectangleAndKeepsNorthUp() {
        let geo = [located("a", day: 0, lat: 10, lon: 20), located("b", day: 1, lat: 12, lon: 20.5), located("c", day: 2, lat: 11, lon: 23)]
        let size = CGSize(width: 160, height: 120)
        let pts = Spells.routePoints(geo, in: size, inset: 10)
        #expect(pts.count == 3)
        for p in pts { #expect(p.x >= 10 - 0.001 && p.x <= 150.001 && p.y >= 10 - 0.001 && p.y <= 110.001) }
        #expect(pts[1].y < pts[0].y)          // further north is higher on screen
        #expect(pts[2].x > pts[0].x)          // further east is further right
    }

    @Test func routeKeepsTheAspectRatioOfTheGround() {
        // 1° north-south is about 1.2 × as long as 1° east-west at 35° latitude… compare against cos(lat).
        let geo = [located("a", day: 0, lat: 35, lon: 139), located("b", day: 1, lat: 36, lon: 140)]
        let pts = Spells.routePoints(geo, in: CGSize(width: 400, height: 400), inset: 0)
        let dx = abs(pts[1].x - pts[0].x), dy = abs(pts[1].y - pts[0].y)
        #expect(abs(dx / dy - cos(35.5 * .pi / 180)) < 0.01)
    }

    @Test func routeWithOnePlaceOrNoneFallsBackToACurve() {
        let size = CGSize(width: 100, height: 80)
        #expect(Spells.routePoints([], in: size).count == 24)
        #expect(Spells.routePoints([located("a", day: 0, lat: 1, lon: 1)], in: size).count == 24)
    }

    @Test func routeIsThinned() {
        let geo = (0..<300).map { located("p\($0)", day: $0, lat: Double($0) / 10, lon: sin(Double($0)) ) }
        #expect(Spells.routePoints(geo, in: CGSize(width: 100, height: 100)).count == 40)
    }

    @Test func projectionCentersASinglePoint() {
        let p = Spells.RouteProjection(points: [GeoPoint(lat: 5, lon: 5)], size: CGSize(width: 100, height: 60), inset: 10)
        let c = p.point(GeoPoint(lat: 5, lon: 5))
        #expect(abs(c.x - 50) < 0.001 && abs(c.y - 30) < 0.001)
    }

    @Test func deckDataWithEverythingAvailable() {
        var lib = dayAssets(count: 30)
        lib += (0..<6).map { asset("live\($0)", "2026-02-0\($0 + 1)T10:00:00Z", live: true) }
        let trip = Trip(startDay: 20260301, endDay: 20260303, name: "Porto", country: "PT", assetIDs: ["g0", "g1", "g2"],
                        center: GeoPoint(lat: 41, lon: -8), distanceKm: 300)
        let geo = (0..<3).map { located("g\($0)", day: 2 - $0, lat: 41 + Double($0) / 10, lon: -8) }
        let d = SpellDeckData.build(assets: lib + geo, namedPeopleCount: 2, trip: trip, tripAssets: geo, today: today)
        #expect(d.availability[.livePortraits]?.isAvailable == true)
        #expect(d.availability[.peopleOverTime]?.isAvailable == true)
        #expect(d.availability[.lastTrip]?.isAvailable == true)
        #expect(d.availability[.play]?.isAvailable == true)
        #expect(d.liveAssets.count == 6)
        #expect(d.liveAssets.first?.id == "live5")      // newest first
        #expect(d.tripAssets.map(\.id) == ["g2", "g1", "g0"])   // oldest first
        #expect(d.tripPhotos.count == 3)
    }

    @Test func deckDataWithNoFacesNoGPSAndNoLivePhotos() {
        let d = SpellDeckData.build(assets: dayAssets(count: 30), namedPeopleCount: 0, trip: nil, tripAssets: [], today: today)
        #expect(d.availability[.livePortraits]?.isAvailable == false)
        #expect(d.availability[.peopleOverTime]?.isAvailable == false)
        #expect(d.availability[.lastTrip]?.isAvailable == false)
        #expect(d.availability[.play]?.isAvailable == false)
        #expect(d.liveAssets.isEmpty && d.tripAssets.isEmpty && d.tripPhotos.isEmpty && d.trip == nil)
    }
}

struct SpellArrangeLabelTests {
    @Test func ordinals() {
        let cases: [(Int, String)] = [(1, "1st"), (2, "2nd"), (3, "3rd"), (4, "4th"), (7, "7th"), (11, "11th"), (12, "12th"),
                                      (13, "13th"), (21, "21st"), (22, "22nd"), (23, "23rd"), (101, "101st"), (111, "111th"), (0, "1st")]
        for (n, text) in cases { #expect(SpellPreferences.ordinal(n) == text) }
    }

    private func availability(unavailable: Set<SpellID> = []) -> [SpellID: SpellAvailability] {
        Dictionary(uniqueKeysWithValues: SpellID.allCases.map { ($0, unavailable.contains($0) ? .unavailable("Needs \($0.rawValue)") : .available) })
    }

    @Test func stateLinePlacesOnlyCountSpellsShownOnHome() {
        let p = SpellPreferences(store: MemoryStore())
        // Default order: years-ago, color, live, people, trip, spin, play.
        let a = availability(unavailable: [.colorOfYear, .peopleOverTime])
        #expect(p.stateLine(for: .yearsAgoToday, availability: a) == "On Home · 1st")
        #expect(p.stateLine(for: .livePortraits, availability: a) == "On Home · 2nd")
        #expect(p.stateLine(for: .lastTrip, availability: a) == "On Home · 3rd")
        p.setHidden(.livePortraits, true)
        #expect(p.stateLine(for: .lastTrip, availability: a) == "On Home · 2nd")
    }

    @Test func stateLineShowsReasonOrHidden() {
        let p = SpellPreferences(store: MemoryStore())
        let a = availability(unavailable: [.peopleOverTime])
        #expect(p.stateLine(for: .peopleOverTime, availability: a) == "Needs people-over-time")
        p.setHidden(.spin, true)
        #expect(p.stateLine(for: .spin, availability: a) == "Hidden")
        // Unavailable wins over hidden: the reason is the more useful line.
        p.setHidden(.peopleOverTime, true)
        #expect(p.stateLine(for: .peopleOverTime, availability: a) == "Needs people-over-time")
        #expect(p.stateLine(for: .play, availability: [:]) == "Not available yet")
    }

    @Test func movingChangesThePlace() {
        let p = SpellPreferences(store: MemoryStore())
        let a = availability()
        p.move(.spin, by: -4)
        #expect(p.stateLine(for: .spin, availability: a) == "On Home · 2nd")
        #expect(p.stateLine(for: .colorOfYear, availability: a) == "On Home · 3rd")
    }
}

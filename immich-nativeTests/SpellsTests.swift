import Testing
import Foundation
@testable import immich_native

private func asset(_ id: String, _ utc: String, offset: Double = 0, image: Bool = true, live: Bool = false, trashed: Bool = false) -> Asset {
    Asset(id: id, fileCreatedAt: ImmichCoding.parseDate(utc)!, localOffsetHours: offset, isImage: image, ratio: 1,
          livePhotoVideoId: live ? "v-\(id)" : nil, isFavorite: false, isTrashed: trashed)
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
        #expect(SpellID.defaultOrder.first == .yearsAgoToday && SpellID.defaultOrder.last == .play)
        #expect(SpellID.spin.rawValue == "spin" && SpellID.yearsAgoToday.rawValue == "years-ago-today")
    }

    @Test func emptyLibraryHasNothingAvailable() {
        let all = Spells.availability(assets: [], namedPeopleCount: 0, lastTrip: nil, today: today)
        #expect(all.count == 7)
        for (_, a) in all {
            #expect(!a.isAvailable)
            #expect(a.reason?.isEmpty == false)
        }
        #expect(all[.peopleOverTime]?.reason == "Needs named people")
        #expect(Spells.yearsAgoToday([], today: today).isEmpty)
        #expect(Spells.colourOfYear([], today: today).count == 12)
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

    @Test func yearsAgoTodayUsesWallClockNotUTC() {
        // 23:30 UTC on Dec 13 at +2 is 01:30 on Dec 14 locally: counts.
        // 01:00 UTC on Dec 14 at -5 is 20:00 on Dec 13 locally: does not.
        let lib = [asset("in", "2024-12-13T23:30:00Z", offset: 2), asset("out", "2023-12-14T01:00:00Z", offset: -5)]
        let groups = Spells.yearsAgoToday(lib, today: today)
        #expect(groups.map(\.year) == [2024])
        #expect(groups.first?.assets.map(\.id) == ["in"])
    }

    @Test func yearsAgoTodayTodayIsWallClockToo() {
        // "today" is a local date: Dec 31 23:30 stays Dec 31 even though UTC would be Jan 1 at -1 offset.
        let t = LocalClock.local(fromUTC: ImmichCoding.parseDate("2026-12-31T23:30:00Z")!, offsetHours: 0)
        let lib = [asset("a", "2025-12-31T12:00:00Z")]
        #expect(Spells.yearsAgoToday(lib, today: t).map(\.year) == [2025])
    }

    @Test func yearsAgoTodayLeapDayOnlyMatchesLeapDay() {
        let leapToday = ImmichCoding.parseDate("2028-02-29T12:00:00Z")!
        let lib = [asset("leap", "2024-02-29T10:00:00Z"), asset("mar", "2025-03-01T10:00:00Z")]
        #expect(Spells.yearsAgoToday(lib, today: leapToday).map(\.year) == [2024])
    }

    // MARK: Colour of your year

    @Test func colourOfYearGroupsCurrentYearByMonth() {
        let lib = [
            asset("jan", "2026-01-10T10:00:00Z"), asset("jan2", "2026-01-20T10:00:00Z"), asset("dec", "2026-12-01T10:00:00Z"),
            asset("old", "2025-06-10T10:00:00Z"),
            asset("gone", "2026-03-10T10:00:00Z", trashed: true),
        ]
        let g = Spells.colourOfYear(lib, today: today)
        #expect(g.map(\.month) == Array(1...12))
        #expect(g[0].assets.map(\.id) == ["jan2", "jan"])
        #expect(g[11].assets.map(\.id) == ["dec"])
        #expect(g.filter { !$0.assets.isEmpty }.count == 2)
        #expect(Spells.availability(.colourOfYear, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func colourOfYearUnavailableWithOnlyOlderYears() {
        let lib = [asset("old", "2025-06-10T10:00:00Z")]
        #expect(!Spells.availability(.colourOfYear, assets: lib, namedPeopleCount: 0, lastTrip: nil, today: today).isAvailable)
    }

    @Test func colourOfYearUsesWallClockAtYearEdges() {
        // 23:00 UTC Dec 31 2025 at +3 is Jan 1 2026 locally: this year, January.
        // 00:30 UTC Jan 1 2026 at -2 is Dec 31 2025 locally: last year.
        let lib = [asset("in", "2025-12-31T23:00:00Z", offset: 3), asset("out", "2026-01-01T00:30:00Z", offset: -2)]
        let g = Spells.colourOfYear(lib, today: today)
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
    func stringArray(forKey key: String) -> [String]? { values[key] }
    func set(_ value: [String], forKey key: String) { values[key] = value }
}

struct SpellPreferencesTests {
    @Test func defaultsWithNothingSaved() {
        let p = SpellPreferences(store: MemoryStore())
        #expect(p.order == SpellID.defaultOrder)
        #expect(p.hidden.isEmpty)
    }

    @Test func savedOrderPersistsAndMergesNewSpells() {
        let store = MemoryStore()
        // An older build saved only five spells, plus an id that no longer exists.
        store.values[SpellPreferences.orderKey] = ["play", "spin", "gone-spell", "years-ago-today", "last-trip", "play"]
        let p = SpellPreferences(store: store)
        #expect(p.order == [.play, .spin, .yearsAgoToday, .lastTrip, .colourOfYear, .livePortraits, .peopleOverTime])
        p.setOrder(SpellID.defaultOrder.reversed())
        #expect(SpellPreferences(store: store).order == SpellID.defaultOrder.reversed())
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
        p.setHidden(.colourOfYear, true)
        let v = p.visible { $0 != .lastTrip }
        #expect(v == [.yearsAgoToday, .livePortraits, .peopleOverTime, .spin, .play])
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

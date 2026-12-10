import Testing
import Foundation
@testable import immich_native

struct DeriveTests {
    @Test func parserMakesChips() {
        let now = ImmichCoding.parseDate("2026-12-10T12:00:00Z")!
        let p = QueryParser(people: [("p1", "Maya"), ("p2", "Sam")], cities: ["Lisbon", "New York"], countries: ["Portugal"], now: now)
        let r = p.parse("Maya beach summer 2025 New York")
        #expect(r.remainder == "beach")
        #expect(r.chips.contains { $0.label == "Maya" })
        #expect(r.chips.contains { $0.label == "Summer 2025" })
        #expect(r.chips.contains { $0.label == "New York" })
        let y = p.parse("dogs 2024")
        #expect(y.remainder == "dogs")
        if case .date(let gte, let lt) = y.chips.first?.kind {
            #expect(LocalClock.year(gte) == 2024 && LocalClock.year(lt) == 2025)
        } else { Issue.record("no date chip") }
        #expect(p.parse("may flowers").chips.isEmpty)   // "may" alone is not a month
    }

    @Test func gapBands() {
        #expect(GapBands.width(gapHours: 5) == 0)
        #expect(GapBands.width(gapHours: 12) == 54)
        #expect(GapBands.width(gapHours: 10_000) == 150)
    }

    @Test func ages() {
        let at = ImmichCoding.parseDay("2024-06-01")!
        #expect(AgeCalculator.label(birthDate: "2021-05-02", at: at) == "3 yrs")
        #expect(AgeCalculator.label(birthDate: "2023-09-01", at: at) == "9 mos")
        #expect(AgeCalculator.label(birthDate: nil, at: at) == nil)
    }

    @Test func homeAndTrips() {
        func asset(_ id: Int, _ day: String, _ hour: Int, _ lat: Double, _ lon: Double, _ country: String) -> Asset {
            let d = ImmichCoding.parseDate("\(day)T\(String(format: "%02d", hour)):00:00Z")!
            return Asset(id: "\(id)", fileCreatedAt: d, localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false,
                         city: country == "PT" ? "Lisbon" : "Tokyo", country: country, latitude: lat, longitude: lon)
        }
        var all: [Asset] = []
        var id = 0
        for day in ["2026-01-01", "2026-01-02", "2026-01-03", "2026-02-01"] { for h in [21, 22, 23] { id += 1; all.append(asset(id, day, h, 38.72, -9.14, "PT")) } }
        for day in ["2026-03-01", "2026-03-02", "2026-03-04"] { for h in [10, 12] { id += 1; all.append(asset(id, day, h, 35.67, 139.65, "JP")) } }
        let home = HomeLocator.detect(all, now: ImmichCoding.parseDate("2026-06-01T00:00:00Z")!)
        #expect(home != nil && abs(home!.lat - 38.72) < 0.01)
        let trips = TripDetector.detect(all, home: home)
        #expect(trips.count == 1)   // 1-day gap (Mar 3) merges
        #expect(trips.first?.days == 4)
        #expect(trips.first?.name == "Tokyo")
    }
}

struct ImpossibleDayTests {
    @Test func beatsAreInLocalTimeOrderAndEmptyHoursNoted() {
        func a(_ id: Int, _ s: String, _ off: Double) -> Asset {
            Asset(id: "\(id)", fileCreatedAt: ImmichCoding.parseDate(s)!, localOffsetHours: off, isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
        }
        // 23:00 UTC at +9 → 08:00 local; 07:00 UTC at -5 → 02:00 local.
        let list = [a(1, "2020-01-01T23:00:00Z", 9), a(2, "2021-06-01T07:00:00Z", -5), a(3, "2019-03-01T18:30:00Z", 0)]
        let beats = ImpossibleDayBuilder.beats(list)
        #expect(beats.map(\.id) == ["2", "1", "3"])
        let hourly = ImpossibleDayBuilder.hourly(list)
        #expect(ImpossibleDayBuilder.emptyNote(hourly) == "Never photographed between 9 and 6 p.m.")
    }
}

struct AudioClipTests {
    @Test func loudestWindowFindsTheBurst() {
        var s = [Float](repeating: 0.01, count: 22050 * 10)
        for i in (22050 * 6)..<(22050 * 8) { s[i] = 0.8 }
        let start = AudioClipFinder.loudestWindowStart(s, window: 22050 * 2, hop: 22050 / 4)
        #expect(abs(start - 22050 * 6) <= 22050 / 4)
    }
}

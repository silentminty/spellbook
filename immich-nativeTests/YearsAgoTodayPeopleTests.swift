import Foundation
import Testing
@testable import immich_native

struct YearsAgoTodayPeopleTests {
    @Test func widenedWindowKeepsOnlyTheRequestedLocalDayAndYear() throws {
        let day = Spells.YearsAgoTodayDay(today: LocalClock.date(year: 2026, month: 1, day: 1))
        let query = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2025))
        #expect(query.filter.takenAt?.gte == LocalClock.date(year: 2024, month: 12, day: 31))
        #expect(query.filter.takenAt?.lt == LocalClock.date(year: 2025, month: 1, day: 3))

        let people = query.people(
            in: try [
                asset("east", utc: "2024-12-31T10:30:00Z", local: "2025-01-01T00:30:00Z"),
                asset("west", utc: "2025-01-02T10:30:00Z", local: "2025-01-01T22:30:00Z"),
                asset("neighbor", utc: "2025-01-01T01:00:00Z", local: "2024-12-31T17:00:00Z"),
                asset("other-year", utc: "2024-01-01T10:30:00Z", local: "2024-01-01T10:30:00Z"),
                asset("trashed", utc: "2025-01-01T00:30:00Z", local: "2025-01-01T00:30:00Z", isTrashed: true),
            ])
        #expect(Set(people.keys) == ["east", "west"])
    }

    @Test func nonLeapFebruary28WidensTheWindowForBothDatesInALeapYear() throws {
        let today = LocalClock.date(year: 2026, month: 2, day: 28)
        let day = Spells.YearsAgoTodayDay(today: today)
        let leapYear = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2024))
        let ordinaryYear = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2025))
        #expect(leapYear.filter.takenAt?.gte == LocalClock.date(year: 2024, month: 2, day: 27))
        #expect(leapYear.filter.takenAt?.lt == LocalClock.date(year: 2024, month: 3, day: 2))
        #expect(ordinaryYear.filter.takenAt?.lt == LocalClock.date(year: 2025, month: 3, day: 2))
        let lateLeapDay = try asset("late", utc: "2024-03-01T09:00:00Z", local: "2024-02-29T23:00:00Z")
        #expect(leapYear.people(in: [lateLeapDay])["late"]?.first?.name == "Sam")

        let leapToday = Spells.YearsAgoTodayDay(today: LocalClock.date(year: 2024, month: 2, day: 29))
        #expect(YearsAgoTodayPeopleStore.Query(day: leapToday, year: 2023) == nil)
    }

    @Test func persistedCacheSeparatesWallClockDaysAndKeepsEmptyYears() throws {
        let today = LocalClock.date(year: 2026, month: 12, day: 21)
        let day = Spells.YearsAgoTodayDay(today: today)
        let sameDayAtNight = Spells.YearsAgoTodayDay(today: today.addingTimeInterval(22 * 3600))
        let tomorrow = Spells.YearsAgoTodayDay(today: today.addingTimeInterval(24 * 3600))
        let query = try #require(YearsAgoTodayPeopleStore.Query(day: sameDayAtNight, year: 2025))
        let otherYear = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2024))
        let missingYear = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2023))
        let otherDay = try #require(YearsAgoTodayPeopleStore.Query(day: tomorrow, year: 2025))
        let snapshot = YearsAgoTodayPeopleStore.DailyCache(
            dayKey: day.key,
            byYear: [
                2025: ["portrait": [PersonDTO(id: "some-person", name: "Sam")]],
                2024: [:],
            ])
        let cache = try JSONDecoder().decode(
            YearsAgoTodayPeopleStore.DailyCache.self, from: JSONEncoder().encode(snapshot))

        #expect(cache.people(for: query)?["portrait"]?.first?.name == "Sam")
        #expect(cache.people(for: otherYear) == [:])
        #expect(cache.people(for: missingYear) == nil)
        #expect(cache.people(for: otherDay) == nil)
    }

    @Test func absentPeopleUseTheNewestFavoriteThenNewestCapture() throws {
        let day = Spells.YearsAgoTodayDay(today: LocalClock.date(year: 2026, month: 12, day: 21))
        let query = try #require(YearsAgoTodayPeopleStore.Query(day: day, year: 2025))
        let favoriteDTO = try asset(
            "favorite", utc: "2025-12-21T08:00:00Z", local: "2025-12-21T08:00:00Z",
            isFavorite: true, withPeople: false)
        let newestDTO = try asset(
            "newest", utc: "2025-12-21T13:00:00Z", local: "2025-12-21T13:00:00Z", withPeople: false)
        let olderDTO = try asset("older", utc: "2025-12-21T07:00:00Z", local: "2025-12-21T07:00:00Z", withPeople: false)
        let people = query.people(in: [favoriteDTO, newestDTO, olderDTO])
        let favorite = Asset(dto: favoriteDTO)
        let newest = Asset(dto: newestDTO)
        let older = Asset(dto: olderDTO)

        #expect(people.isEmpty)
        #expect(Spells.yearsAgoTodayCover([newest, favorite, older], peopleByAssetID: people)?.id == "favorite")
        #expect(Spells.yearsAgoTodayCover([older, newest], peopleByAssetID: people)?.id == "newest")
    }

    private func asset(
        _ id: String, utc: String, local: String, isTrashed: Bool = false, isFavorite: Bool = false,
        withPeople: Bool = true
    ) throws -> AssetDTO {
        var fields: [String: Any] = [
            "id": id, "type": "IMAGE", "fileCreatedAt": utc, "localDateTime": local,
            "isTrashed": isTrashed, "isFavorite": isFavorite,
        ]
        if withPeople { fields["people"] = [["id": "some-person", "name": "Sam"]] }
        return try ImmichCoding.decoder().decode(AssetDTO.self, from: JSONSerialization.data(withJSONObject: fields))
    }
}

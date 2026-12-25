import Foundation
import Testing
@testable import immich_native

struct HomeHeaderTests {
    @Test func titleUsesFullWeekdayAndMonthNamesAtTheAgeBoundaries() {
        let today = LocalClock.date(year: 2026, month: 12, day: 21)
        func date(_ day: Int) -> Date {
            LocalClock.date(year: 2026, month: 12, day: day)
        }
        let formatter = DateFormatter()
        formatter.timeZone = LocalClock.calendar.timeZone

        #expect(HomeHeader.title(for: nil, today: today) == "Today")
        #expect(HomeHeader.title(for: today, today: today) == "Today")
        let lateYesterday = date(20).addingTimeInterval(23 * 3600)
        #expect(HomeHeader.title(for: lateYesterday, today: today) == "Yesterday")

        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        #expect(HomeHeader.title(for: date(19), today: today) == formatter.string(from: date(19)))
        #expect(HomeHeader.title(for: date(15), today: today) == formatter.string(from: date(15)))

        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        #expect(HomeHeader.title(for: date(14), today: today) == formatter.string(from: date(14)))
    }

    @Test func homeFallsBackToTheNewestDayWhenTodayHasNoPhotos() {
        func asset(_ id: String, day: Int) -> Asset {
            Asset(
                id: id, fileCreatedAt: LocalClock.date(year: 2026, month: 12, day: day), localOffsetHours: 0,
                isImage: true, ratio: 1, durationMs: nil, livePhotoVideoId: nil, isFavorite: false, isTrashed: false,
                thumbhash: nil, city: nil, country: nil)
        }
        let sunday = [asset("a", day: 20), asset("b", day: 20)]
        let week = [
            (day: LocalClock.date(year: 2026, month: 12, day: 20), assets: sunday),
            (day: LocalClock.date(year: 2026, month: 12, day: 18), assets: [asset("c", day: 18)]),
        ]
        #expect(HomeData.lead(day: [], week: week).map(\.id) == ["a", "b"])
        let today = [asset("t", day: 22)]
        #expect(HomeData.lead(day: today, week: week).map(\.id) == ["t"])
        #expect(HomeData.lead(day: [], week: []).isEmpty)
    }
}

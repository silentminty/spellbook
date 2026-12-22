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
}

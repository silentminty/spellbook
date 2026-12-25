import Foundation
import Testing
@testable import immich_native

struct PeopleCaptionTests {
    private let today = LocalClock.date(year: 2026, month: 12, day: 23)

    @Test(arguments: [
        (2026, false, "July"), (2026, true, "July · favorite"),
        (2025, false, "July · 1 year ago"), (2023, true, "July · 3 years ago · favorite"),
    ])
    func namesTheMonthWithoutRepeatingTheYear(year: Int, favorite: Bool, line: String) {
        let date = LocalClock.date(year: year, month: 7, day: 14)
        #expect(PeopleCaption.line(date: date, favorite: favorite, today: today) == line)
    }
}

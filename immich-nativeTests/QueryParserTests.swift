import Foundation
import Testing
@testable import immich_native

/// The time words `QueryParser` knows.
struct QueryParserTests {
    private func parser(_ day: String = "2026-12-26", firstYear: Int? = 2023) -> QueryParser {
        QueryParser(
            people: [], cities: [], countries: [], firstYear: firstYear,
            now: ImmichCoding.parseDate("\(day)T12:00:00Z")!)
    }

    private func days(_ from: (Int, Int, Int), _ to: (Int, Int, Int)) -> Range<Date> {
        LocalClock.date(year: from.0, month: from.1, day: from.2)..<LocalClock.date(year: to.0, month: to.1, day: to.2)
    }

    /// The only chip's label, with the years it covers.
    private func everyYear(_ query: String, _ parser: QueryParser) -> (label: String, ranges: [Range<Date>])? {
        let chips = parser.parse(query).chips
        guard chips.count == 1, case .everyYear(let ranges) = chips[0].kind else { return nil }
        return (chips[0].label, ranges)
    }

    /// The only chip's label and dates.
    private func once(_ query: String, _ parser: QueryParser) -> (label: String, range: Range<Date>)? {
        let chips = parser.parse(query).chips
        guard chips.count == 1, case .date(let gte, let lt) = chips[0].kind else { return nil }
        return (chips[0].label, gte..<lt)
    }

    @Test func aSeasonWithoutAYearMeansEveryYear() throws {
        let summer = try #require(everyYear("summer", parser()))
        #expect(summer.label == "Every summer")
        #expect(summer.ranges == (2023...2026).map { days(($0, 6, 1), ($0, 9, 1)) })
    }

    @Test func everyIsPartOfThePhrase() {
        let result = parser().parse("beach Every  Summer")
        #expect(result.remainder == "beach")
        #expect(result.chips.map(\.phrase) == ["every summer"])
    }

    @Test func aMonthAndChristmasWithoutAYearMeanEveryYear() throws {
        let june = try #require(everyYear("june", parser()))
        #expect(june.label == "Every June")
        #expect(june.ranges.first == days((2023, 6, 1), (2023, 7, 1)))
        let christmas = try #require(everyYear("christmas", parser()))
        #expect(christmas.label == "Every Christmas")
        #expect(christmas.ranges.last == days((2026, 12, 20), (2027, 1, 1)))
        #expect(christmas.ranges.count == 4)
    }

    @Test func winterReachesBackToTheFirstJanuary() throws {
        let winter = try #require(everyYear("winter", parser()))
        #expect(winter.ranges.first == days((2022, 12, 1), (2023, 3, 1)))
        #expect(winter.ranges.last == days((2026, 12, 1), (2027, 3, 1)))
    }

    @Test func withoutALibraryItCoversTwentyYears() throws {
        let summer = try #require(everyYear("summer", parser(firstYear: nil)))
        #expect(summer.ranges.count == 20)
        #expect(summer.ranges.first == days((2007, 6, 1), (2007, 9, 1)))
    }

    @Test func aYearAfterItMeansThatOne() throws {
        let summer = try #require(once("summer 2025", parser()))
        #expect(summer.label == "Summer 2025")
        #expect(summer.range == days((2025, 6, 1), (2025, 9, 1)))
    }

    @Test func lastSummerIsTheLatestThatHasEnded() throws {
        #expect(once("last summer", parser("2026-12-26"))?.range == days((2026, 6, 1), (2026, 9, 1)))
        #expect(once("last summer", parser("2026-07-15"))?.range == days((2025, 6, 1), (2025, 9, 1)))
        #expect(once("last summer", parser("2026-09-01"))?.label == "Summer 2026")
        #expect(parser().parse("last summer").remainder.isEmpty)
    }

    @Test func theOtherSeasonsMonthsAndChristmasHaveALastOne() {
        let december = parser("2026-12-26")
        #expect(once("last winter", december)?.range == days((2025, 12, 1), (2026, 3, 1)))
        #expect(once("last spring", december)?.label == "Spring 2026")
        #expect(once("last autumn", december)?.label == "Autumn 2026")
        #expect(once("last fall", december)?.label == "Fall 2026")
        #expect(once("last christmas", december)?.label == "Christmas 2025")
        #expect(once("last may", december)?.label == "May 2026")
        // A winter that is still running hasn't ended.
        #expect(once("last winter", parser("2027-01-15"))?.label == "Winter 2025")
    }

    @Test func thisSummerIsThisYears() {
        #expect(once("this summer", parser())?.label == "Summer 2026")
        #expect(once("this christmas", parser())?.label == "Christmas 2026")
        #expect(once("this winter", parser("2027-01-15"))?.range == days((2026, 12, 1), (2027, 3, 1)))
    }

    @Test func yearsAgoIsThatCalendarYear() {
        for query in ["two years ago", "2 years ago"] {
            #expect(once(query, parser())?.range == days((2024, 1, 1), (2025, 1, 1)), "\(query)")
            #expect(once(query, parser())?.label == "2024", "\(query)")
        }
        for query in ["a year ago", "one year ago", "1 year ago"] {
            #expect(once(query, parser())?.label == "2025", "\(query)")
        }
        #expect(parser().parse("beach two years ago").remainder == "beach")
        #expect(parser().parse("years ago").chips.isEmpty)
    }

    @Test func punctuationAroundWordsIsIgnored() {
        var parser = parser()
        parser.people = [("m", "Maya"), ("j", "Sam Jr.")]
        parser.cities = ["New York", "St. Louis"]
        parser.countries = ["Japan"]
        func read(_ query: String) -> [String] { parser.parse(query).chips.map(\.label) }
        #expect(read("Maya, New York, last summer.") == ["Maya", "Summer 2026", "New York"])
        #expect(read("Japan! Summer, 2025?") == ["Summer 2025", "Japan"])
        #expect(read("Sam Jr., St. Louis.") == ["Sam Jr.", "St. Louis"])
        #expect(read("sam jr in st louis") == ["Sam Jr.", "St. Louis"])
        #expect(read("“Two years ago”, videos.") == ["2024", "Videos"])
        // Not part of a longer word, and a dash still stands between two words.
        #expect(read("mayan ruins").isEmpty)
        #expect(read("summer - 2025") == ["Every summer", "2025"])
        // The words that are left keep theirs.
        #expect(parser.parse("Maya, red car, beach.").remainder == "red car, beach.")
    }

    @Test func statesAreRecognized() {
        var parser = parser()
        parser.people = [("m", "Maya")]
        parser.cities = ["New York", "Colorado Springs"]
        parser.countries = ["Mexico"]
        parser.states = ["Colorado", "New York", "New Mexico"]
        func read(_ query: String) -> [String] { parser.parse(query).chips.map { "\($0.icon) \($0.kind) \($0.label)" } }
        #expect(read("Colorado") == ["mappin state Colorado"])
        #expect(read("colorado springs") == ["mappin city Colorado Springs"])
        #expect(read("new mexico, mexico") == ["mappin state New Mexico", "mappin country Mexico"])
        // Of the same name the city wins, unless the state is asked for.
        #expect(read("new york") == ["mappin city New York"])
        #expect(read("New York State") == ["mappin state New York"])
        let sentence = parser.parse("Maya in Colorado last summer")
        #expect(sentence.chips.map(\.label) == ["Maya", "Summer 2026", "Colorado"])
        #expect(sentence.remainder == "in")
    }

    @Test func mayAloneIsNotAMonth() {
        #expect(parser().parse("may flowers").chips.isEmpty)
        #expect(everyYear("every may", parser())?.label == "Every May")
    }
}

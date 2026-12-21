import Testing
import Foundation
@testable import immich_native

struct SpellReadingTests {
    private let all = SpellID.defaultOrder
    private func day(_ d: Int) -> Date { LocalClock.date(year: 2026, month: 3, day: d) }

    @Test func heroIsInTheMiddle() {
        let draw = SpellReading.draw(visible: all, hero: .spin, today: day(10))
        #expect(draw.cards.count == 3)
        #expect(draw.cards[1] == .spin)
    }

    @Test func threeDistinctCards() {
        for d in 1...28 {
            let draw = SpellReading.draw(visible: all, hero: .yearsAgoToday, today: day(d))
            #expect(Set(draw.cards).count == 3)
        }
        let noHero = SpellReading.draw(visible: all, hero: nil, today: day(5))
        #expect(Set(noHero.cards).count == 3)
    }

    @Test func fewerThanThreeVisible() {
        #expect(SpellReading.draw(visible: [], hero: nil, today: day(1)).cards.isEmpty)
        let one = SpellReading.draw(visible: [.spin], hero: .spin, today: day(1))
        #expect(one.cards == [.spin] && one.rest.isEmpty)
        let two = SpellReading.draw(visible: [.spin, .play], hero: .spin, today: day(1))
        #expect(two.cards == [.spin, .play] && two.rest.isEmpty)
    }

    @Test func sameWithinADayChangesNextDay() {
        let morning = LocalClock.calendar.date(byAdding: .hour, value: 7, to: day(10))!
        let night = LocalClock.calendar.date(byAdding: .hour, value: 22, to: day(10))!
        #expect(SpellReading.draw(visible: all, hero: .spin, today: morning) == SpellReading.draw(visible: all, hero: .spin, today: night))
        #expect(SpellReading.draw(visible: all, hero: .spin, today: day(10)) != SpellReading.draw(visible: all, hero: .spin, today: day(11)))
    }

    @Test func restIsVisibleMinusCardsInSavedOrder() {
        let order: [SpellID] = [.play, .spin, .silver, .passport, .lastTrip, .goldenHour]
        let draw = SpellReading.draw(visible: order, hero: .silver, today: day(3))
        #expect(draw.rest == order.filter { !draw.cards.contains($0) })
        #expect(draw.cards.count + draw.rest.count == order.count)
    }

    @Test func ignoresAHeroThatIsNotVisible() {
        let draw = SpellReading.draw(visible: [.spin, .play, .silver, .passport], hero: .yearsAgoToday, today: day(2))
        #expect(!draw.cards.contains(.yearsAgoToday))
        #expect(draw.cards.count == 3)
    }
}

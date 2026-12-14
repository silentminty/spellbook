import Testing
@testable import immich_native

struct MonthJumpTests {
    @Test func exactMonthWins() {
        #expect(MonthJump.nearest(to: 202603, in: [202601, 202603, 202606]) == 202603)
    }

    @Test func picksTheClosestMonth() {
        #expect(MonthJump.nearest(to: 202604, in: [202601, 202606]) == 202606)
        #expect(MonthJump.nearest(to: 202602, in: [202601, 202606]) == 202601)
    }

    @Test func tieGoesToTheLaterMonth() {
        #expect(MonthJump.nearest(to: 202603, in: [202601, 202605]) == 202605)
    }

    @Test func distanceCrossesYearBoundaries() {
        #expect(MonthJump.nearest(to: 202601, in: [202511, 202606]) == 202511)
    }

    @Test func emptyHasNoAnswer() {
        #expect(MonthJump.nearest(to: 202603, in: []) == nil)
    }
}

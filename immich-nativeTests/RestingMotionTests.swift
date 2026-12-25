import Foundation
import Testing
@testable import immich_native

struct RestingMotionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func theClockFollowsTheTimeUntilItRests() {
        let clock = RestingClock()
        #expect(clock.time(at: start) == 1_000)
        #expect(clock.time(at: start + 5) == 1_005)
    }

    @Test func theClockStandsStillAtRestAndGoesOnFromThere() {
        var clock = RestingClock()
        clock.rest(true, at: start + 5)
        #expect(clock.time(at: start + 5) == 1_005)
        #expect(clock.time(at: start + 60) == 1_005)
        clock.rest(false, at: start + 60)
        #expect(clock.time(at: start + 60) == 1_005)
        #expect(clock.time(at: start + 62) == 1_007)
        clock.rest(true, at: start + 70)
        clock.rest(false, at: start + 100)
        #expect(clock.time(at: start + 101) == 1_016)
    }

    @Test func aRestThatIsAnnouncedTwiceCountsOnce() {
        var clock = RestingClock()
        clock.rest(false, at: start)
        clock.rest(true, at: start + 1)
        clock.rest(true, at: start + 8)
        clock.rest(false, at: start + 10)
        clock.rest(false, at: start + 12)
        #expect(clock.time(at: start + 12) == 1_003)
    }

    @Test func theSheenSweepsAtTheStartOfEachPeriodAndThenRests() throws {
        let rhythm = SheenRhythm(period: 6)
        #expect(rhythm.progress(at: 12) == 0)
        #expect(abs(try #require(rhythm.progress(at: 12.55)) - 0.5) < 0.001)
        #expect(rhythm.progress(at: 13.2) == nil)
        #expect(rhythm.progress(at: 17.9) == nil)
        #expect(rhythm.untilNext(at: 12.5) == 0)
        #expect(abs(rhythm.untilEnd(at: 12.5) - 0.6) < 0.001)
        #expect(abs(rhythm.untilNext(at: 14) - 4) < 0.001)
        #expect(rhythm.untilEnd(at: 14) == 0)
    }

    @Test func aPageIsInFrontUntilSomethingCoversIt() {
        let router = Router()
        #expect(router.showsRoot(of: .home))
        #expect(!router.showsRoot(of: .allPhotos))
        router.push(.trips)
        #expect(!router.showsRoot(of: .home))
        router.pop(in: .home)
        #expect(router.showsRoot(of: .home))
        router.openSearch()
        #expect(!router.showsRoot(of: .home))
        router.showSearch = false
        router.go(.allPhotos)
        #expect(!router.showsRoot(of: .home))
        #expect(router.showsRoot(of: .allPhotos))
    }

    @Test func aViewerCoversThePageUnderIt() {
        let router = Router()
        router.viewer = ViewerRequest(photos: ViewerPhotos([]), index: 0)
        #expect(!router.showsRoot(of: .home))
        router.viewer = nil
        #expect(router.showsRoot(of: .home))
    }
}

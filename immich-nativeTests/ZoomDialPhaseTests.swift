import Testing
@testable import immich_native

struct ZoomDialPhaseTests {
    @Test func startsOnSections() {
        let p = ZoomDialPhase()
        #expect(!p.showsLevels)
        #expect(!p.waitingToReturn)
    }

    @Test func scrollingShowsLevelsAndStaysOnAfterItStops() {
        var p = ZoomDialPhase()
        p.scroll(true)
        #expect(p.showsLevels && !p.waitingToReturn)
        p.scroll(false)
        #expect(p.showsLevels && p.waitingToReturn)
        p.lingerExpired()
        #expect(!p.showsLevels)
    }

    @Test func scrollingAgainCancelsTheReturnAndRestartsTheTimer() {
        var p = ZoomDialPhase()
        p.scroll(true); p.scroll(false)
        let waiting = p.generation
        p.scroll(true)
        #expect(!p.waitingToReturn)
        p.scroll(false)
        #expect(p.waitingToReturn && p.generation != waiting)
    }

    @Test func touchingTheLevelsKeepsThemUntilReleased() {
        var p = ZoomDialPhase()
        p.scroll(true); p.scroll(false)
        p.touch(true)
        #expect(!p.waitingToReturn && p.showsLevels)
        p.lingerExpired()   // a stale timer firing mid-touch changes nothing visible
        #expect(p.showsLevels)
        p.touch(false)
        #expect(p.showsLevels && p.waitingToReturn)
    }

    @Test func touchingTheSectionsDoesNotFlipToLevels() {
        var p = ZoomDialPhase()
        p.touch(true)
        #expect(!p.showsLevels)
        p.touch(false)
        #expect(!p.showsLevels && !p.waitingToReturn)
    }

    @Test func repeatedEventsDoNotRestartTheTimer() {
        var p = ZoomDialPhase()
        p.scroll(true); p.scroll(false)
        let g = p.generation
        p.scroll(false)
        #expect(p.generation == g)
    }

    @Test func neighborStepsAlongZoomLevels() {
        let levels = ZoomLevel.allCases
        #expect(DialSections.neighbor(of: .months, offset: 1, in: levels) == .days)
        #expect(DialSections.neighbor(of: .years, offset: -1, in: levels) == nil)
    }
}

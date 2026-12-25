import CoreGraphics
import Testing
@testable import immich_native

struct YearsCorridorTests {
    private let corridor = YearsCorridor(years: [2025, 2023, 2022, 2019, 2016, 2014])

    @Test func aYearWithoutPhotosLeavesItsGap() {
        #expect(corridor.depths == [0, 2, 3, 6, 9, 11])
    }

    @Test func aGapOfMoreThanFiveYearsCountsAsFive() {
        #expect(YearsCorridor(years: [2025, 2020, 2008, 2007]).depths == [0, 5, 10, 11])
    }

    @Test func everyYearHasAFloorLineAndOnlyThoseWithPhotosAreMarked() {
        let floor = YearsCorridor(years: [2025, 2022]).floor
        #expect(floor.map(\.label) == ["2025", "2024", "2023", "2022"])
        #expect(floor.map(\.depth) == [0, 1, 2, 3])
        #expect(floor.map(\.hasPhotos) == [true, false, false, true])
    }

    @Test func aLongGapHasOneFloorLineThatSaysHowLongItIs() {
        let floor = YearsCorridor(years: [2025, 2013]).floor
        #expect(floor.map(\.label) == ["2025", "12 years", "2013"])
        #expect(floor.map(\.depth) == [0, 2.5, 5])
        #expect(floor.map(\.hasPhotos) == [true, false, true])
    }

    @Test func aFiveYearGapStillShowsEveryYear() {
        #expect(YearsCorridor(years: [2025, 2020]).floor.count == 6)
    }

    @Test func fartherIsSmallerDarkerAndWalkedPastIsGone() {
        #expect(YearsCorridor.scale(0) == 1)
        #expect(YearsCorridor.scale(2) < YearsCorridor.scale(1))
        #expect(YearsCorridor.scale(-0.5) > 1)
        #expect(YearsCorridor.darkness(0) == 0)
        #expect(abs(YearsCorridor.darkness(3) - 0.18) < 1e-9)
        #expect(YearsCorridor.darkness(40) == 0.55)
        #expect(YearsCorridor.opacity(3) == 1)
        #expect(YearsCorridor.opacity(-0.9) == 0)
        #expect(YearsCorridor.captionOpacity(0) == 1)
        #expect(YearsCorridor.captionOpacity(1) == 0)
        #expect(YearsCorridor.floorOpacity(-1) == 0)
        #expect(YearsCorridor.floorOpacity(30) == 0)
    }

    @Test func yearsHangByTurnsToEitherSide() {
        #expect(YearsCorridor.side(0) == 0)
        for index in 1..<30 { #expect((YearsCorridor.side(index) > 0) == (index % 2 == 1)) }
    }

    @Test func yourSideMovesFromOneYearToTheNext() {
        #expect(corridor.side(at: 0) == 0)
        #expect(corridor.side(at: 1) == 65)
        #expect(corridor.side(at: 2) == 130)
        #expect(corridor.side(at: -0.4) == 0)
        #expect(corridor.side(at: 40) == YearsCorridor.side(5))
    }

    @Test func dragRightOrDownGoesBackInTime() {
        #expect(YearsCorridor.travel(CGSize(width: 90, height: -40)) == 90)
        #expect(YearsCorridor.travel(CGSize(width: 20, height: 60)) == 60)
        #expect(corridor.index(releasing: CGSize(width: 60, height: 0), from: 1) == 2)
        #expect(corridor.index(releasing: CGSize(width: 0, height: -60), from: 1) == 0)
        #expect(corridor.index(releasing: CGSize(width: 45, height: 0), from: 1) == 1)
        #expect(corridor.index(releasing: CGSize(width: 900, height: 0), from: 1) == 2)
    }

    @Test func aDragFollowsTheFingerToTheNextYear() {
        // 2025 to 2023 is two years, all of them within one swipe.
        #expect(corridor.position(dragging: CGSize(width: 120, height: 0), from: 0) == 1)
        #expect(corridor.position(dragging: CGSize(width: 500, height: 0), from: 0) == 2)
        #expect(corridor.position(dragging: CGSize(width: -240, height: 0), from: 1) == 0)
    }

    @Test func bothEndsGiveALittleAndStop() {
        #expect(corridor.position(dragging: CGSize(width: -240, height: 0), from: 0) == -0.4)
        #expect(corridor.position(dragging: CGSize(width: 240, height: 0), from: 5) == 11.4)
        #expect(corridor.index(releasing: CGSize(width: -240, height: 0), from: 0) == 0)
        #expect(corridor.index(releasing: CGSize(width: 240, height: 0), from: 5) == 5)
    }

    @Test func theYearBarAndAReturnFindTheClosestYear() {
        #expect(corridor.index(nearest: nil) == 0)
        #expect(corridor.index(nearest: 2019) == 3)
        // A year whose photos were deleted.
        #expect(corridor.index(nearest: 2017) == 4)
        #expect(corridor.index(nearest: 1990) == 5)
        #expect(corridor.clamped(-3) == 0)
        #expect(corridor.clamped(99) == 5)
        #expect(YearsCorridor(years: []).index(nearest: 2020) == 0)
    }

    @Test func aLongWalkTakesNoMoreThanNineTenthsOfASecond() {
        #expect(YearsCorridor.duration(from: 0, to: 1) == 0.6)
        #expect(YearsCorridor.duration(from: 0, to: 30) == 0.9)
    }

    @Test func theFrontPhotoAndItsNeighborsAreSharp() {
        #expect((0..<6).filter { YearsCorridor.isSharp($0, front: 2) } == [1, 2, 3])
    }

    @Test func peopleAreAskedForTheFrontYearAndTheTwoBehind() {
        #expect(corridor.peopleYears(front: 0) == [2025, 2023, 2022])
        #expect(corridor.peopleYears(front: 5) == [2014])
    }

    @Test func theDrawingsPhoneHasTheDrawingsNumbers() {
        let stage = YearsCorridor.Stage(size: CGSize(width: 390, height: 844), top: 124, bottom: 758)
        #expect(stage.horizon == 120)
        #expect(abs(stage.ground - 712) < 1)
        #expect(abs(stage.front.width - 300) < 1)
        #expect(abs(stage.front.height - 410) < 1)
        #expect(abs(stage.front.minY - 292) < 1)
        #expect(abs(stage.front.midX - 195) < 0.001)
    }

    @Test(arguments: [
        // Screen, bottom of the title, top of the bar.
        (CGSize(width: 390, height: 844), 124.0, 748.0),
        (CGSize(width: 375, height: 667), 97.0, 605.0),
        (CGSize(width: 320, height: 568), 130.0, 506.0),
        (CGSize(width: 874, height: 402), 52.0, 320.0),
        (CGSize(width: 667, height: 375), 60.0, 313.0),
        // Large text.
        (CGSize(width: 375, height: 667), 190.0, 605.0),
    ])
    func theFrontPhotoStaysBetweenTheTitleAndTheBar(size: CGSize, top: Double, bottom: Double) {
        let stage = YearsCorridor.Stage(size: size, top: top, bottom: bottom)
        #expect(stage.front.minY >= top)
        #expect(stage.front.maxY <= bottom)
        #expect(stage.front.width > 0 && stage.front.width <= size.width)
    }
}

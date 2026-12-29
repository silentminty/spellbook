import CoreGraphics
import Testing
@testable import SpellBook

struct YearsCorridorTests {
    private let corridor = YearsCorridor(years: [2025, 2023, 2022, 2019, 2016, 2014])

    @Test func aYearWithoutPhotosLeavesItsGap() {
        #expect(corridor.depths == [0, 2, 3, 6, 9, 11])
    }

    @Test func aGapOfMoreThanFiveYearsCountsAsFive() {
        #expect(YearsCorridor(years: [2025, 2020, 2008, 2007]).depths == [0, 5, 10, 11])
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
    }

    @Test func olderYearsRecedeUpAndToTheLeft() {
        let stage = YearsCorridor.Stage(size: CGSize(width: 390, height: 844), top: 124, bottom: 758)
        let frames = stride(from: -0.8, through: 12, by: 0.4).map(stage.frame(ahead:))
        for (near, far) in zip(frames, frames.dropFirst()) {
            #expect(far.midX < near.midX)
            #expect(far.minY < near.minY)
        }
        // The nearest ones peek out on the left of the one in front of them.
        #expect(stage.frame(ahead: 1).minX < stage.front.minX - 10)
        #expect(stage.frame(ahead: 2).minX < stage.frame(ahead: 1).minX - 10)
    }

    @Test func dragRightOrDownGoesBackInTime() {
        #expect(YearsCorridor.isSideways(CGSize(width: 90, height: -40)))
        #expect(!YearsCorridor.isSideways(CGSize(width: 20, height: 60)))
        #expect(YearsCorridor.travel(CGSize(width: 90, height: -40), isSideways: true) == 90)
        #expect(YearsCorridor.travel(CGSize(width: 90, height: -40), isSideways: false) == -40)
        #expect(corridor.index(releasing: 60, from: 1) == 2)
        #expect(corridor.index(releasing: -60, from: 1) == 0)
        #expect(corridor.index(releasing: 45, from: 1) == 1)
        #expect(corridor.index(releasing: 900, from: 1) == 2)
    }

    @Test func aDragFollowsTheFingerToTheNextYear() {
        // 2025 to 2023 is two years, all of them within one swipe.
        #expect(corridor.position(dragging: 120, from: 0) == 1)
        #expect(corridor.position(dragging: 500, from: 0) == 2)
        #expect(corridor.position(dragging: -240, from: 1) == 0)
    }

    @Test func bothEndsGiveALittleAndStop() {
        #expect(corridor.position(dragging: -240, from: 0) == -0.4)
        #expect(corridor.position(dragging: 240, from: 5) == 11.4)
        #expect(corridor.index(releasing: -240, from: 0) == 0)
        #expect(corridor.index(releasing: 240, from: 5) == 5)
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

    @Test func aLongWalkIsNotMuchSlower() {
        #expect(YearsCorridor.duration(from: 0, to: 1) == 0.45)
        #expect(YearsCorridor.duration(from: 0, to: 30) == 0.6)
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

    @Test func theDrawingsPadHasTheDrawingsNumbers() {
        let wide = YearsCorridor.Stage(
            size: CGSize(width: 1180, height: 820), top: 126, bottom: 736, room: .wide, safeTop: 24)
        #expect(abs(wide.front.minY - 64) < 1)
        #expect(abs(wide.front.height - 630) < 1)
        #expect(abs(wide.front.midX - 800) < 1)
        #expect(abs(wide.horizon - 388) < 1)
        let tall = YearsCorridor.Stage(
            size: CGSize(width: 820, height: 1180), top: 126, bottom: 1096, room: .tall, safeTop: 24)
        #expect(abs(tall.front.minY - 306) < 1)
        #expect(abs(tall.front.height - 740) < 1)
        #expect(abs(tall.front.midX - 490) < 1)
        #expect(abs(tall.horizon - 150) < 1)
    }

    @Test func onlyAnIPadWindowWithRoomLeavesTheIPhoneLayout() {
        func room(_ width: Double, _ height: Double, isPad: Bool = true) -> YearsCorridor.Room {
            YearsCorridor.Room(window: CGSize(width: width, height: height), isPad: isPad)
        }
        #expect(room(1180, 820) == .wide)
        #expect(room(820, 1180) == .tall)
        #expect(room(744, 1133) == .tall)
        #expect(room(390, 820) == .narrow)
        #expect(room(1180, 480) == .narrow)
        #expect(room(956, 440, isPad: false) == .narrow)
    }

    @Test(arguments: [(1376.0, 1032.0), (1180, 820), (1133, 744), (820, 700), (820, 1180), (744, 1133), (720, 600)])
    func theFrontPhotoFitsEveryIPadWindow(width: Double, height: Double) {
        let size = CGSize(width: width, height: height)
        let room = YearsCorridor.Room(window: size, isPad: true)
        let stage = YearsCorridor.Stage(size: size, top: 126, bottom: height - 88, room: room, safeTop: 24)
        #expect(stage.front.maxY < height - 88)
        #expect(stage.front.maxX < width - 32)
        // Beside the title and the share button, or under them.
        #expect(room == .wide ? stage.front.minX > 370 && stage.front.maxX < width - 88 : stage.front.minY > 126)
        // Each older year peeks out on the left of the one before it.
        let edges = (0..<8).map { stage.frame(ahead: Double($0)).minX }
        #expect(zip(edges, edges.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test func theJumpListIsASheetOnlyInALargeWindow() {
        #expect(JumpSheet.fits(CGSize(width: 1180, height: 776)))
        #expect(JumpSheet.fits(CGSize(width: 820, height: 1136)))
        #expect(!JumpSheet.fits(CGSize(width: 375, height: 776)))
        #expect(!JumpSheet.fits(CGSize(width: 956, height: 440)))
        #expect(JumpSheet.height(header: 266, rows: 3, window: CGSize(width: 1180, height: 776)) == 410)
        #expect(JumpSheet.height(header: 266, rows: 30, window: CGSize(width: 1180, height: 776)) == 696)
    }
}

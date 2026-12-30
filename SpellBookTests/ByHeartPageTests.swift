import CoreGraphics
import Foundation
import Testing
@testable import SpellBook

struct ByHeartPageTests {
    @Test func theFrameTakesTwoColorsFromTheThumbhashsOppositeCorners() {
        // Left half red, right half blue, 8 x 8.
        var pixels: [UInt8] = []
        for _ in 0..<8 { for x in 0..<8 { pixels += x < 4 ? [200, 20, 20, 255] : [20, 20, 200, 255] } }
        let (start, end) = ByHeartPage.frameColors(from: Thumbhash.RGBA(width: 8, height: 8, pixels: pixels))
        func channels(_ hex: UInt32) -> (Int, Int, Int) { (Int(hex >> 16 & 255), Int(hex >> 8 & 255), Int(hex & 255)) }
        #expect(channels(start).0 > channels(start).2)
        #expect(channels(end).2 > channels(end).0)
        // The lower right is held darker than the upper left.
        #expect(channels(end).2 < 200)
    }

    @Test func aPhotoWithoutAThumbhashGetsAQuietPair() {
        let nothing = ByHeartPage.frameColors(from: nil)
        #expect(nothing.0 != nothing.1)
        #expect(ByHeartPage.frameColors(from: Thumbhash.RGBA(width: 0, height: 0, pixels: [])) == nothing)
        #expect(ByHeartPage.frameColors(from: Thumbhash.RGBA(width: 4, height: 4, pixels: [1, 2, 3])) == nothing)
    }

    @Test func theDateAndLineNameTheDayThePlaceAndTheAge() {
        let asset = Asset(
            id: "a", fileCreatedAt: LocalClock.dateFromDayKey(20191005).addingTimeInterval(12 * 3600),
            localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: true, isTrashed: false, city: "Banff")
        let caption = ByHeartPage.caption(for: asset, today: LocalClock.dateFromDayKey(20261223))
        #expect(caption.title == "October 5, 2019")
        #expect(caption.detail == "Saturday · Banff · 7 years ago")
        #expect(caption.accessibility == "Favorite, Saturday, October 5, 2019, Banff")
    }

    @Test func aPhotoWithoutAPlaceLeavesItOut() {
        let asset = Asset(
            id: "a", fileCreatedAt: LocalClock.dateFromDayKey(20191005).addingTimeInterval(12 * 3600),
            localOffsetHours: 0,
            isImage: false, ratio: 1, isFavorite: true, isTrashed: false, city: "")
        let caption = ByHeartPage.caption(for: asset, today: LocalClock.dateFromDayKey(20261223))
        #expect(caption.detail == "Saturday · 7 years ago")
        #expect(caption.accessibility == "Favorite video, Saturday, October 5, 2019")
    }
}

struct ByHeartMotionTests {
    @Test func anArrivalTakesAboutEightTenthsOfASecond() {
        #expect(abs(ByHeartMotion.arrivalDuration - 0.81) < 0.0001)
        #expect(ByHeartMotion.slideDuration == 0.26 && ByHeartMotion.colorDuration == 0.55)
        // The date is in before the color has finished.
        #expect(ByHeartMotion.captionDelay + ByHeartMotion.captionDuration < ByHeartMotion.colorDuration)
    }

    @Test func aShortDragSettlesBackAndALongOrFastOneMovesOn() {
        func decide(_ width: CGFloat, height: CGFloat = 0, velocity: CGFloat = 0, next: Bool = true, back: Bool = true)
            -> ByHeartMotion.Swipe
        {
            ByHeartMotion.swipe(
                translation: CGSize(width: width, height: height), velocity: CGSize(width: velocity, height: 0),
                hasNext: next, hasBack: back)
        }
        #expect(decide(-30) == .settle && decide(30) == .settle && decide(-50) == .settle)
        #expect(decide(-51) == .next && decide(51) == .back)
        // A flick in the direction of the drag moves on even when short; one against it doesn't.
        #expect(decide(-20, velocity: -900) == .next && decide(20, velocity: 900) == .back)
        #expect(decide(-20, velocity: 900) == .settle)
        #expect(decide(-5, velocity: -900) == .settle)
        // More up and down than sideways settles.
        #expect(decide(-80, height: 120) == .settle)
    }

    @Test func aSideWithNothingOnItSettlesBack() {
        let size = CGSize(width: 200, height: 0), none = CGSize.zero
        #expect(ByHeartMotion.swipe(translation: size, velocity: none, hasNext: true, hasBack: false) == .settle)
        #expect(
            ByHeartMotion.swipe(
                translation: CGSize(width: -200, height: 0), velocity: none, hasNext: false, hasBack: true) == .settle)
    }

    @Test func theDragFollowsTheFingerAndGivesALittleAtTheFirstPhoto() {
        #expect(ByHeartMotion.travel(forDrag: -120, distance: 400, hasNext: true, hasBack: false) == -120)
        #expect(ByHeartMotion.travel(forDrag: 90, distance: 400, hasNext: false, hasBack: true) == 90)
        #expect(ByHeartMotion.travel(forDrag: 900, distance: 400, hasNext: true, hasBack: true) == 400)
        #expect(ByHeartMotion.travel(forDrag: -900, distance: 400, hasNext: true, hasBack: true) == -400)
        let little = ByHeartMotion.travel(forDrag: 300, distance: 400, hasNext: true, hasBack: false)
        #expect(
            little > 0 && little <= 60
                && little < ByHeartMotion.travel(forDrag: 600, distance: 400, hasNext: true, hasBack: false) + 0.0001)
        #expect(ByHeartMotion.travel(forDrag: -300, distance: 400, hasNext: false, hasBack: true) < 0)
        #expect(ByHeartMotion.travel(forDrag: 0, distance: 400, hasNext: false, hasBack: false) == 0)
    }

    @Test func aSlideAlreadyPartWayOverTakesLess() {
        #expect(ByHeartMotion.slideTime(from: 0, distance: 400) == ByHeartMotion.slideDuration)
        #expect(abs(ByHeartMotion.slideTime(from: -100, distance: 400) - 0.195) < 0.0001)
        #expect(ByHeartMotion.slideTime(from: 400, distance: 400) == 0.12)
    }

    @Test func theColorSpreadsFromTheHeartOverTheWholeWall() {
        #expect(ByHeartMotion.spread(progress: 0, reach: 700).radius == 0)
        let end = ByHeartMotion.spread(progress: 1, reach: 700)
        // Nothing is left to cover at the end: the solid part has reached the farthest corner.
        #expect(end.solid == 700 && end.radius == 700 + ByHeartMotion.edgeWidth)
        let half = ByHeartMotion.spread(progress: 0.5, reach: 700)
        #expect(half.radius == end.radius / 2 && half.radius - half.solid == ByHeartMotion.edgeWidth)
        #expect(
            ByHeartMotion.spread(progress: 3, reach: 700) == end
                && ByHeartMotion.spread(progress: -1, reach: 700).radius == 0)
    }

    @Test func theHeartBeatsOnceInTheFirstSixTenths() {
        #expect(ByHeartMotion.heartScale(progress: 0) == 1 && ByHeartMotion.heartScale(progress: 1) == 1)
        #expect(abs(ByHeartMotion.heartScale(progress: 0.3) - 1.38) < 0.0001)
        #expect(ByHeartMotion.heartScale(progress: 0.6) == 1 && ByHeartMotion.heartScale(progress: 0.7) == 1)
        #expect(ByHeartMotion.heartScale(progress: 0.1) > 1 && ByHeartMotion.heartScale(progress: 0.1) < 1.38)
        // Grey until the beat starts, pink soon after.
        #expect(ByHeartMotion.heartPinkness(progress: 0) == 0 && ByHeartMotion.heartPinkness(progress: 0.08) == 1)
        #expect(ByHeartMotion.heartPinkness(progress: 1) == 1)
    }

    @Test func theTilesColorSpreadsFromTheHeartToTheFarthestCorner() {
        // A heart near the bottom left of a 358 x 204 tile: the upper right corner is the farthest.
        let heart = CGPoint(x: 24, y: 170)
        let reach = ByHeartMotion.reach(from: heart, in: CGSize(width: 358, height: 204))
        #expect(abs(reach - (334.0 * 334.0 + 170.0 * 170.0).squareRoot()) < 0.0001)
        #expect(ByHeartMotion.reach(from: CGPoint(x: 0, y: 0), in: CGSize(width: 30, height: 40)) == 50)
        // Nothing is spread at the start; at the end the solid part has passed the corner, with the 110 pt edge outside it.
        #expect(ByHeartMotion.tileSpread(progress: 0, reach: reach).radius == 0)
        let end = ByHeartMotion.tileSpread(progress: 1, reach: reach)
        #expect(abs(end.solid - reach) < 0.0001 && abs(end.radius - end.solid - 110) < 0.0001)
        // Part way, the soft edge is still 110 pt wide, and never wider than the circle itself.
        let half = ByHeartMotion.tileSpread(progress: 0.5, reach: reach)
        #expect(abs(half.radius - half.solid - 110) < 0.0001)
        #expect(ByHeartMotion.tileSpread(progress: 0.05, reach: reach).solid == 0)
        #expect(
            ByHeartMotion.tileSpread(progress: 3, reach: reach) == end
                && ByHeartMotion.tileSpread(progress: -1, reach: reach).radius == 0)
    }

    @Test func theTilesHeartBeatsHarderAndItsGreyIsLighter() {
        #expect(abs(ByHeartMotion.tileHeartScale(progress: 0.175) - 1.6) < 0.0001)
        #expect(ByHeartMotion.tileHeartScale(progress: 0) == 1 && ByHeartMotion.tileHeartScale(progress: 1) == 1)
        // Pink through the beat, and like every other tile's icon before and after it.
        #expect(ByHeartMotion.tileHeartPinkness(progress: 0) == 0 && ByHeartMotion.tileHeartPinkness(progress: 1) == 0)
        #expect(
            ByHeartMotion.tileHeartPinkness(progress: 0.08) == 1 && ByHeartMotion.tileHeartPinkness(progress: 0.5) == 1)
        #expect(
            ByHeartMotion.tileGreySaturation == 0 && ByHeartMotion.tileGreyBrightness == 0.66
                && ByHeartMotion.tileGreyContrast == 0.95)
        #expect(ByHeartMotion.tileFadeDuration + ByHeartMotion.tileColorDuration > 1.19)
    }
}

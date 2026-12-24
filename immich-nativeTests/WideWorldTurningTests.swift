import CoreGraphics
import Foundation
import simd
import Testing
@testable import immich_native

struct WideWorldTurningTests {
    private typealias Phone = WideWorldTurning.PhoneAngles

    // MARK: The wall

    @Test func aPanoramaIsAsFarAroundAsItIsWide() {
        let wall = WideWorldWall(ratio: 4, isSphere: false)
        #expect(wall.sweep == 4 && wall.height == 1)
        let long = WideWorldWall(ratio: 8, isSphere: false)
        #expect(long.sweep == 5.2)
        #expect(abs(long.height! - 0.65) < 1e-9)
        #expect(WideWorldWall(ratio: 2, isSphere: true).height == nil)
    }

    @Test(arguments: [2.3, 4, 8, 14] as [Double], [0.46, 2.16, 0.75, 1.33] as [Double])
    func noBandsShowAboveOrBelow(ratio: Double, aspect: Double) throws {
        let wall = WideWorldWall(ratio: ratio, isSphere: false)
        let height = try #require(wall.height)
        // The middle column is where the screen reaches highest on the wall.
        let top = tan(wall.verticalFOV(aspect: aspect) * .pi / 360)
        #expect(top <= height / 2)
        #expect(top > height / 2 * 0.99)
        // At the farthest turn the screen's side is still on the photo.
        let limit = try #require(wall.yawLimit(aspect: aspect))
        #expect(limit + wall.horizontalFOV(aspect: aspect) / 2 <= wall.sweep * 90 / .pi + 1e-9)
    }

    @Test func aSphereKeepsTheViewersLensAndGoesAround() {
        let wall = WideWorldWall(ratio: 2, isSphere: true)
        #expect(abs(wall.verticalFOV(aspect: 390.0 / 844) - 75) < 1e-9)
        #expect(wall.yawLimit(aspect: 390.0 / 844) == nil)
    }

    @Test func theFlatFrameIsLinedUpWithTheMiddleOfTheView() {
        let size = CGSize(width: 390, height: 844)
        let wall = WideWorldWall(ratio: 4, isSphere: false)
        let middle = wall.flatFrame(yaw: 0, pitch: 0, size: size, crop: nil)
        #expect(abs(middle.midX - 195) < 1e-9 && abs(middle.midY - 422) < 1e-9)
        #expect(abs(middle.width / middle.height - 4) < 1e-9)
        #expect(middle.height >= 844)
        // Looking right moves the picture left.
        #expect(wall.flatFrame(yaw: 30, pitch: 0, size: size, crop: nil).midX < 195)
    }

    @Test func aSpheresCropIsGuessedFromItsShape() {
        #expect(SphereCrop.estimate(ratio: 2) == .full(width: 3600, height: 1800))
        let band = SphereCrop.estimate(ratio: 4)
        #expect(band.isValid && band.topLatitude == 45 && band.bottomLatitude == -45)
        let part = SphereCrop.estimate(ratio: 1)
        #expect(part.isValid && part.leftLongitude == -90 && part.rightLongitude == 90)
    }

    // MARK: Turning

    @Test func turningThePhoneRightShowsWhatIsToTheRight() throws {
        var turning = WideWorldTurning(limit: 90)
        let start = try #require(Phone(view: SphereMath.view(yaw: 10, pitch: 0)))
        let right = try #require(Phone(view: SphereMath.view(yaw: 40, pitch: 0)))
        turning.phone(start)
        #expect(turning.yaw == 0)
        turning.phone(right)
        #expect(abs(turning.yaw - 30) < 1e-9)
    }

    @Test func draggingThePhotoLeftShowsWhatIsToTheRight() {
        var turning = WideWorldTurning(limit: 90)
        turning.drag(dx: -100, dy: 50, degreesPerPoint: 0.1)
        #expect(abs(turning.yaw - 10) < 1e-9)
        // A panorama stays level.
        #expect(turning.pitch == 0)
    }

    @Test func thePhoneAndTheFingerAddUp() {
        var turning = WideWorldTurning(limit: 90)
        turning.phone(Phone(heading: 0, pitch: 0))
        turning.drag(dx: -100, dy: 0, degreesPerPoint: 0.1)
        turning.phone(Phone(heading: 5, pitch: 0))
        #expect(abs(turning.yaw - 15) < 1e-9)
    }

    @Test func aSphereFollowsUpAndDownAndGoesAllTheWayAround() {
        var turning = WideWorldTurning(followsPitch: true, yaw: 170)
        turning.phone(Phone(heading: 170, pitch: 0))
        turning.phone(Phone(heading: -170, pitch: 20))
        #expect(abs(turning.yaw - -170) < 1e-9 && abs(turning.pitch - 20) < 1e-9)
        turning.drag(dx: 0, dy: 10_000, degreesPerPoint: 0.1)
        #expect(turning.pitch == SphereMath.maxPitch)
    }

    @Test func theHeadingHoldsWhileThePhoneTips() throws {
        for pitch in [-80.0, -30, 0, 45, 85] {
            let angles = try #require(Phone(view: SphereMath.view(yaw: 30, pitch: pitch)))
            #expect(abs(angles.heading - 30) < 1e-9 && abs(angles.pitch - pitch) < 1e-6)
        }
        // Rolled onto its side there is no level side left to read a heading from.
        let rolled = simd_double3x3(rows: [SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)])
        #expect(Phone(view: rolled) == nil)
    }

    @Test(arguments: [1.0, -1.0])
    func anEndStopsSoftlyAndTurningBackMovesAtOnce(side: Double) {
        var turning = WideWorldTurning(limit: 40)
        turning.phone(Phone(heading: 0, pitch: 0))
        var last = 0.0
        for step in 1...120 {
            turning.phone(Phone(heading: side * Double(step), pitch: 0))
            #expect(turning.yaw * side >= last && turning.yaw * side <= 40)
            last = turning.yaw * side
        }
        #expect(last > 39.9)
        // 80° past the end, one degree back moves the view one degree.
        turning.phone(Phone(heading: side * 119, pitch: 0))
        #expect(abs(turning.yaw * side - (last - 1)) < 1e-9)
    }

    @Test func theSoftStopIsFreeUntilItsZoneAndTheSameAtAnyFrameRate() {
        #expect(WideWorldTurning.approach(0, by: 30, limit: 40) == 30)
        let once = WideWorldTurning.approach(30, by: 12, limit: 40)
        var often = 30.0
        for _ in 0..<12 { often = WideWorldTurning.approach(often, by: 1, limit: 40) }
        #expect(abs(once - often) < 1e-9 && once < 40)
        #expect(WideWorldTurning.approach(0, by: 5, limit: 0) == 0)
    }

    @Test func momentumCarriesOnAndDies() {
        var turning = WideWorldTurning()
        turning.fling(vx: -900, vy: 0, degreesPerPoint: 0.1)
        #expect(turning.isCoasting)
        var other = turning
        for _ in 0..<600 { turning.coast(seconds: 1.0 / 60) }
        for _ in 0..<1200 { other.coast(seconds: 1.0 / 120) }
        #expect(!turning.isCoasting && turning.yaw > 20 && turning.yaw < 30)
        #expect(abs(turning.yaw - other.yaw) < 0.5)
        turning.fling(vx: -1, vy: 0, degreesPerPoint: 0.1)
        #expect(!turning.isCoasting)
    }

    @Test func aNarrowerLimitPullsTheViewBackIn() {
        var turning = WideWorldTurning(limit: 90, yaw: 80)
        turning.setLimit(50)
        #expect(turning.yaw == 50)
    }

    @Test func aReleasedPhoneStartsAgainFromTheCurrentView() {
        var turning = WideWorldTurning(limit: 90)
        turning.phone(Phone(heading: 0, pitch: 0))
        turning.releasePhone()
        turning.phone(Phone(heading: 60, pitch: 0))
        #expect(turning.yaw == 0)
    }

    // MARK: The strip

    @Test func theStripsWindowShowsWhereYouLook() {
        let strip = WideWorldStrip(wall: WideWorldWall(ratio: 4, isSphere: false), crop: nil)
        let middle = strip.windows(yaw: 0, horizontalFOV: 30, width: 196)
        #expect(middle.count == 1 && abs((middle[0].lowerBound + middle[0].upperBound) / 2 - 98) < 1e-9)
        let far = strip.windows(yaw: 500, horizontalFOV: 30, width: 196)
        #expect(far[0].upperBound == 196)
        #expect(abs(strip.degrees(forDrag: 196, width: 196) - strip.span) < 1e-9)
    }

    @Test func theWindowOfAFullTurnComesBackOnTheOtherSide() {
        let strip = WideWorldStrip(wall: WideWorldWall(ratio: 2, isSphere: true), crop: nil)
        let split = strip.windows(yaw: 180, horizontalFOV: 36, width: 200)
        #expect(split.count == 2)
        #expect(split.contains { abs($0.lowerBound - -10) < 1e-9 })
        #expect(split.contains { abs($0.lowerBound - 190) < 1e-9 })
    }

    // MARK: The place

    private func asset(_ id: String, city: String? = nil, sphere: Bool = false) -> Asset {
        Asset(id: id, fileCreatedAt: Date(timeIntervalSince1970: 0), localOffsetHours: 0, isImage: true, ratio: 4,
              isFavorite: false, isTrashed: false, city: city, projectionType: sphere ? "EQUIRECTANGULAR" : nil)
    }

    @Test func aDeletedPlaceGivesWayToTheNextOne() {
        let old = ["a", "b", "c", "d"].map { asset($0) }
        func next(_ id: String, _ remaining: [String]) -> String? {
            WideWorldRules.place(after: id, in: old, remaining: remaining.map { asset($0) })?.id
        }
        #expect(next("b", ["a", "c", "d"]) == "c")
        #expect(next("b", ["a", "d"]) == "d")
        #expect(next("d", ["a", "b", "c"]) == "c")
        #expect(next("a", []) == nil)
    }

    @Test func voiceOverNamesThePhoto() {
        #expect(WideWorldRules.label(for: asset("a", city: "Grand Canyon"), monthYear: "October 2019", index: 2, count: 14)
                == "Panorama, Grand Canyon, October 2019, 3 of 14")
        #expect(WideWorldRules.label(for: asset("a", sphere: true), monthYear: "May 2020", index: nil, count: 1)
                == "360° photo, May 2020")
    }

    @Test func zoomingInLetsAPanoramaLookUpAndDown() {
        let wall = WideWorldWall(ratio: 4, isSphere: false), aspect = 390.0 / 844
        #expect(wall.pitchLimit(aspect: aspect)! < 0.01)
        let limit = wall.pitchLimit(aspect: aspect, zoom: 3)!
        #expect(limit > 10)
        #expect(wall.yawLimit(aspect: aspect, zoom: 3)! > wall.yawLimit(aspect: aspect)!)
        var turning = WideWorldTurning(limit: 50)
        turning.turn(yaw: 0, pitch: 20)
        #expect(turning.pitch == 0)
        turning.setLimit(60, pitch: limit)
        turning.turn(yaw: 0, pitch: 90)
        #expect(turning.pitch == limit)
        // Back at its own size it is level again.
        turning.setLimit(50)
        #expect(turning.pitch == 0)
    }

    @Test func bothKindsZoomOutToo() {
        let range = WideWorldWall(ratio: 2, isSphere: true).zoomRange(aspect: 390.0 / 844)
        #expect(range.lowerBound < 0.6 && range.upperBound == 4)
        let panorama = WideWorldWall(ratio: 4, isSphere: false), aspect = 390.0 / 844
        let farthest = panorama.zoomRange(aspect: aspect).lowerBound
        #expect(farthest < 0.5)
        // A short one stops where both of its ends show.
        let short = WideWorldWall(ratio: 1, isSphere: false)
        let all = short.horizontalFOV(aspect: aspect, zoom: short.zoomRange(aspect: aspect).lowerBound)
        #expect(all <= short.sweep * 180 / .pi && all > 50)
    }

    @Test func aShortPanoramaHasNoBandsOnAWideScreen() {
        let wall = WideWorldWall(ratio: 1, isSphere: false)
        #expect(wall.horizontalFOV(aspect: 1.4) <= wall.sweep * 180 / .pi)
    }
}

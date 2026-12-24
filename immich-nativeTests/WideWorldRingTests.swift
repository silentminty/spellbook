import CoreGraphics
import Foundation
import simd
import Testing
@testable import immich_native

struct WideWorldRingTests {
    private let phone = CGSize(width: 390, height: 844)

    // MARK: The camera

    /// Where a point of the scene lands on the screen, in points.
    private func project(_ point: SIMD3<Double>, _ camera: WideWorldCamera, size: CGSize) -> CGPoint {
        let local = SphereMath.view(yaw: camera.yaw, pitch: camera.pitch).transpose * (point - camera.position)
        let clip = camera.projection(aspect: size.width / size.height, near: 0.01, far: 50) * SIMD4(local, 1)
        return CGPoint(x: (clip.x / clip.w + 1) / 2 * size.width, y: (1 - clip.y / clip.w) / 2 * size.height)
    }

    @Test(arguments: [0.0, 65, -140])
    func theRingSitsWhereTheMockupHasIt(yaw: Double) {
        let camera = WideWorldCamera.pose(progress: 0, yaw: yaw, pitch: 0, fov: 53, size: phone, ring: .page(phone))
        let middle = project(.zero, camera, size: phone)
        #expect(abs(middle.x - 195) < 1e-6 && abs(middle.y - 384) < 1)
        // The ring's sideways points, seen from wherever the camera stands.
        let side = SphereMath.view(yaw: yaw, pitch: 0) * SIMD3(1, 0, 0)
        let width = project(side, camera, size: phone).x - project(-side, camera, size: phone).x
        #expect(abs(width - 324) < 8)
        #expect(camera.position.y > 0)
    }

    @Test func theStepEndsExactlyAsStandingInside() {
        let camera = WideWorldCamera.pose(progress: 1, yaw: 30, pitch: 12, fov: 75, size: phone, ring: .page(phone))
        #expect(camera == WideWorldCamera(position: .zero, yaw: 30, pitch: 12, fov: 75, shift: .zero))
    }

    /// A little world on the shelf and the same ring in the whole window have to look the same.
    @Test func aRingLooksTheSameWhereverItIs() {
        let onShelf = WideWorldCamera.pose(progress: 0, yaw: 20, pitch: 0, fov: 53, size: CGSize(width: 358, height: 270),
                                           ring: .init(center: CGPoint(x: 179, y: 120), radius: 110))
        let inWindow = WideWorldCamera.pose(progress: 0, yaw: 20, pitch: 0, fov: 53, size: phone,
                                            ring: .init(center: CGPoint(x: 195, y: 620), radius: 110))
        for point in [SIMD3(0.0, 0, 0), SIMD3(1, 0.5, 0), SIMD3(0, -0.7, 1), SIMD3(-0.6, 0.7, -0.8)] {
            let a = project(point, onShelf, size: CGSize(width: 358, height: 270)), b = project(point, inWindow, size: phone)
            #expect(abs(a.x + 16 - b.x) < 0.01 && abs(a.y + 500 - b.y) < 0.01)
        }
    }

    @Test func aShortScreenStillHoldsTheRing() {
        let size = CGSize(width: 844, height: 390)
        let camera = WideWorldCamera.pose(progress: 0, yaw: 0, pitch: 0, fov: 40, size: size, ring: .page(size))
        let width = project(SIMD3(1, 0, 0), camera, size: size).x - project(SIMD3(-1, 0, 0), camera, size: size).x
        #expect(width < 390 * 0.5)
    }

    // MARK: The step

    @Test func theStepTakesAboutASecondAndAlwaysEnds() {
        var flight = WideWorldFlight(inside: false)
        #expect(flight.isAtRing)
        flight.go(inside: true)
        #expect(!flight.isSettled && !flight.isInside && !flight.isAtRing)
        for _ in 0..<62 { flight.advance(seconds: 1.0 / 60) }
        #expect(!flight.isSettled)
        for _ in 0..<2 { flight.advance(seconds: 1.0 / 60) }
        #expect(flight.isInside && flight.eased == 1)
    }

    @Test func turningRoundPartWayGoesBackFromThere() {
        var flight = WideWorldFlight(inside: false)
        flight.go(inside: true)
        flight.advance(seconds: 0.5)
        let there = flight.eased
        flight.go(inside: false)
        #expect(flight.eased == there)
        flight.advance(seconds: 0.5)
        #expect(flight.isAtRing && flight.eased == 0)
        flight.go(inside: true)
        flight.finish()
        #expect(flight.isInside)
    }

    // MARK: The slow turn

    @Test func aPanoramaTurnsBackAtItsEnds() {
        var turn = WideWorldSlowTurn()
        var yaw = 0.0
        var farthest = 0.0, nearest = 0.0
        for _ in 0..<600 {
            yaw = turn.step(yaw, limit: 20, seconds: 1.0 / 30)
            farthest = max(farthest, yaw)
            nearest = min(nearest, yaw)
        }
        #expect(farthest == 20 && nearest == -20)
    }

    @Test func aSphereKeepsGoing() {
        var turn = WideWorldSlowTurn()
        var yaw = 0.0
        for _ in 0..<100 { yaw = turn.step(yaw, limit: nil, seconds: 1) }
        #expect(yaw == 900 && turn.direction == 1)
    }

    // MARK: The colors of All places

    @Test func thePageTakesSkyAndGroundFromThePhotoInTheMiddle() throws {
        // Two rows: light blue over brown.
        let colors = try #require(WideWorldColors(rgba: [140, 180, 240, 255, 120, 80, 40, 255], width: 1, height: 2))
        #expect(colors.sky.z > colors.sky.x && colors.ground.x > colors.ground.z)
        // White words stay readable, also on snow.
        #expect(colors.sky.max() <= WideWorldColors.skyBrightness + 1e-9)
        #expect(colors.ground.max() <= WideWorldColors.groundBrightness + 1e-9)

        let other = WideWorldColors.night
        #expect(WideWorldColors.blend([(colors, 0), (other, 600)], reach: 500) == colors)
        let half = try #require(WideWorldColors.blend([(colors, -200), (other, 200)], reach: 500))
        #expect(simd_length(half.sky - (colors.sky + other.sky) / 2) < 1e-9)
        #expect(WideWorldColors.blend([], reach: 500) == nil)
    }
}

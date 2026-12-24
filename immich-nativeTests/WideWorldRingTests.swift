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
        let focal = size.height / 2 / tan(camera.fov * .pi / 360)
        return CGPoint(x: size.width / 2 + local.x / -local.z * focal, y: size.height / 2 - local.y / -local.z * focal)
    }

    @Test(arguments: [0.0, 65, -140])
    func theRingSitsWhereTheMockupHasIt(yaw: Double) {
        let camera = WideWorldCamera.pose(progress: 0, yaw: yaw, pitch: 0, fov: 53, size: phone)
        let middle = project(.zero, camera, size: phone)
        #expect(abs(middle.x - 195) < 1e-6 && abs(middle.y - 384) < 1)
        // The ring's sideways points, seen from wherever the camera stands.
        let side = SphereMath.view(yaw: yaw, pitch: 0) * SIMD3(1, 0, 0)
        let width = project(side, camera, size: phone).x - project(-side, camera, size: phone).x
        #expect(abs(width - 324) < 8)
        #expect(camera.position.y > 0)
    }

    @Test func theStepEndsExactlyAsStandingInside() {
        let camera = WideWorldCamera.pose(progress: 1, yaw: 30, pitch: 12, fov: 75, size: phone)
        #expect(camera == WideWorldCamera(position: .zero, yaw: 30, pitch: 12, fov: 75))
    }

    @Test func zoomingBringsTheRingCloserAroundItsMiddle() {
        func width(_ zoom: Double) -> Double {
            let camera = WideWorldCamera.pose(progress: 0, yaw: 0, pitch: 0, fov: 53, size: phone, zoom: zoom)
            #expect(abs(project(.zero, camera, size: phone).y - 384) < 1)
            return project(SIMD3(1, 0, 0), camera, size: phone).x - project(SIMD3(-1, 0, 0), camera, size: phone).x
        }
        #expect(abs(width(2) / width(1) - 2) < 0.01)
        // It makes no difference inside.
        #expect(WideWorldCamera.pose(progress: 1, yaw: 30, pitch: 12, fov: 75, size: phone, zoom: 3)
            == WideWorldCamera.pose(progress: 1, yaw: 30, pitch: 12, fov: 75, size: phone))
    }

    @Test func aShortScreenStillHoldsTheRing() {
        let size = CGSize(width: 844, height: 390)
        let camera = WideWorldCamera.pose(progress: 0, yaw: 0, pitch: 0, fov: 40, size: size)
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
}

import CoreGraphics
import Foundation
import simd

/// The ring on the Wide world page: where the camera is on its way in, and the ring's slow turn. Everything here is
/// pure.
nonisolated struct WideWorldCamera: Equatable, Sendable {
    /// How far the camera stands from the middle of the ring, in ring radii.
    static let ringDistance = 5.0
    /// How far above the ring it looks down from, in degrees.
    static let ringElevation = 24.0

    /// Where a ring is on the screen: its middle, and its radius in points.
    struct Ring: Equatable, Sendable {
        var center: CGPoint
        var radius: Double

        /// The ring on the page: as wide as on the mockup's phone (390 × 844), but never so wide that a short screen
        /// can't hold it.
        static func page(_ size: CGSize) -> Ring {
            Ring(center: CGPoint(x: size.width / 2, y: size.height * 384 / 844),
                 radius: min(size.width * 162 / 390, size.height * 0.22))
        }
    }

    var position: SIMD3<Double>
    var yaw: Double
    var pitch: Double
    /// Vertical field of view in degrees.
    var fov: Double
    /// How far the picture is moved on the screen, in halves of the screen, to the right and up. Moving it, not
    /// turning the camera, keeps a ring's shape the same wherever it is.
    var shift: SIMD2<Double>

    /// The camera on its way from seeing the ring (`progress` 0) to standing in the middle (1). Standing there it
    /// has `pitch` and `fov`; `yaw` is the same throughout, so what is at the far side of the ring is what you
    /// face inside.
    static func pose(progress: Double, yaw: Double, pitch: Double, fov insideFOV: Double, size: CGSize, ring: Ring) -> Self {
        let width = max(1, size.width), height = max(1, size.height)
        let focalLength = max(1, ring.radius) * (ringDistance * ringDistance - 1).squareRoot()
        let ringFOV = 2 * atan(height / 2 / focalLength) * 180 / .pi

        let e = min(1, max(0, progress))
        let distance = ringDistance * (1 - e)
        let angle = yaw * .pi / 180, elevation = ringElevation * .pi / 180
        let back = SIMD3(-sin(angle), 0, cos(angle))
        let position = back * (distance * cos(elevation)) + SIMD3(0, distance * sin(elevation), 0)
        return WideWorldCamera(position: position, yaw: yaw,
                               pitch: -ringElevation * (1 - e) + pitch * e,
                               fov: ringFOV + (insideFOV - ringFOV) * e,
                               shift: SIMD2(ring.center.x / width * 2 - 1, 1 - ring.center.y / height * 2) * (1 - e))
    }

    /// The projection for `fov` and `shift` on a screen `aspect` wide.
    func projection(aspect: Double, near: Double, far: Double) -> simd_double4x4 {
        let focal = 1 / tan(fov * .pi / 360)
        return simd_double4x4(columns: (SIMD4(focal / max(1e-6, aspect), 0, 0, 0), SIMD4(0, focal, 0, 0),
                                        SIMD4(-shift.x, -shift.y, (far + near) / (near - far), -1),
                                        SIMD4(0, 0, 2 * far * near / (near - far), 0)))
    }
}

/// The step in and out. It always ends at one end or the other; turning round part way goes back from there.
nonisolated struct WideWorldFlight: Equatable, Sendable {
    static let duration = 1.05

    /// 0 at the ring, 1 inside, before easing.
    private(set) var progress: Double
    private(set) var goingIn: Bool

    init(inside: Bool) {
        progress = inside ? 1 : 0
        goingIn = inside
    }

    var isSettled: Bool { progress == (goingIn ? 1 : 0) }
    var isInside: Bool { goingIn && isSettled }
    var isAtRing: Bool { !goingIn && isSettled }
    /// How far the camera has come, eased at both ends.
    var eased: Double { progress * progress * (3 - 2 * progress) }

    mutating func go(inside: Bool) { goingIn = inside }

    mutating func advance(seconds: Double) {
        let step = max(0, seconds) / Self.duration
        progress = goingIn ? min(1, progress + step) : max(0, progress - step)
    }

    mutating func finish() { progress = goingIn ? 1 : 0 }
}

/// The ring turns slowly by itself; a panorama turns back at its ends and a 360° photo keeps going.
nonisolated struct WideWorldSlowTurn: Equatable, Sendable {
    static let degreesPerSecond = 9.0

    private(set) var direction = 1.0

    /// The next yaw after `seconds`, for a ring that turns between ±`limit`, or all the way around when nil.
    mutating func step(_ yaw: Double, limit: Double?, seconds: Double) -> Double {
        let next = yaw + direction * Self.degreesPerSecond * max(0, seconds)
        guard let limit else { return next }
        if next >= limit { direction = -1; return limit }
        if next <= -limit { direction = 1; return -limit }
        return next
    }
}

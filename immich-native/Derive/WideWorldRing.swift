import CoreGraphics
import Foundation
import simd

/// The ring on the Wide world page and the ways between places: where the camera is on its way in, the ring's
/// slow turn, the swipe to another place and the marks that show where you are. Everything here is pure.
nonisolated struct WideWorldCamera: Equatable, Sendable {
    /// How far the camera stands from the middle of the ring, in ring radii.
    static let ringDistance = 5.0
    /// How far above the ring it looks down from, in degrees.
    static let ringElevation = 24.0
    /// The ring's radius on a 390 × 844 screen, in points, and how high up its middle sits.
    static let ringRadius = 162.0
    static let ringCenter = 384.0

    var position: SIMD3<Double>
    var yaw: Double
    var pitch: Double
    /// Vertical field of view in degrees.
    var fov: Double

    /// The camera on its way from seeing the ring (`progress` 0) to standing in the middle (1). Standing there it
    /// has `pitch` and `fov`; `yaw` is the same throughout, so what is at the far side of the ring is what you
    /// face inside.
    static func pose(progress: Double, yaw: Double, pitch: Double, fov insideFOV: Double, size: CGSize) -> Self {
        let width = size.width > 0 ? size.width : 390, height = size.height > 0 ? size.height : 844
        // As wide as on the mockup's phone, but never so wide that a short screen can't hold it.
        let radius = min(width * ringRadius / 390, height * 0.22)
        let focalLength = radius * (ringDistance * ringDistance - 1).squareRoot()
        let ringFOV = 2 * atan(height / 2 / focalLength) * 180 / .pi
        // Looking a little below the ring's middle lifts it up the screen.
        let raise = (422 - ringCenter) / 844
        let lift = atan(raise * 2 * tan(ringFOV * .pi / 360)) * 180 / .pi

        let e = min(1, max(0, progress))
        let distance = ringDistance * (1 - e)
        let angle = yaw * .pi / 180, elevation = ringElevation * .pi / 180
        let back = SIMD3(-sin(angle), 0, cos(angle))
        let position = back * (distance * cos(elevation)) + SIMD3(0, distance * sin(elevation), 0)
        return WideWorldCamera(position: position, yaw: yaw,
                               pitch: -(ringElevation + lift) * (1 - e) + pitch * e,
                               fov: ringFOV + (insideFOV - ringFOV) * e)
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

/// Swiping up goes to the next place in the list and down to the one before, one screen for each.
nonisolated enum WideWorldSwipe {
    /// How much of the finger's movement shows where there is no further place.
    static let resistance = 0.3
    /// A slow drag past this part of the screen changes places; so does a flick faster than `flick` points a second.
    static let threshold = 0.18
    static let flick = 450.0

    /// Whether a drag that starts this way is for changing places. It keeps that answer until it ends. Where a
    /// finger `looksAround`, inside a 360° photo, up and down belongs to the view.
    static func changesPlace(dx: Double, dy: Double, looksAround: Bool) -> Bool { !looksAround && abs(dy) > abs(dx) }

    /// Where the photo on show sits while the finger has moved it `drag` points down (negative is up).
    static func offset(drag: Double, index: Int, count: Int, height: Double) -> Double {
        let open = drag < 0 ? index < count - 1 : index > 0
        let value = open ? drag : drag * resistance
        return min(height, max(-height, value))
    }

    /// The change of index when the finger lets go: -1, 0 or 1.
    static func step(drag: Double, velocity: Double, index: Int, count: Int, height: Double) -> Int {
        // A flick back the way it came cancels.
        let flicked = abs(velocity) > flick
        if flicked, drag * velocity < 0 { return 0 }
        guard flicked || abs(drag) > height * threshold, drag != 0 else { return 0 }
        let step = drag < 0 ? 1 : -1
        return (0..<count).contains(index + step) ? step : 0
    }
}

/// The marks at the right edge: one for each place, at most seven, the one on show longer.
nonisolated enum WideWorldTicks {
    static let maximum = 7

    /// The places that get a mark, as indexes; none when there is only one place.
    static func shown(index: Int, count: Int) -> Range<Int> {
        guard count > 1 else { return 0..<0 }
        let size = min(count, maximum)
        let first = min(count - size, max(0, index - size / 2))
        return first..<(first + size)
    }
}

import CoreGraphics
import Foundation
import simd

/// The shape of the photo around you on the Wide world page, and what a camera standing in the middle of it sees.
nonisolated struct WideWorldWall: Equatable, Sendable {
    /// How far the photo goes around, in radians.
    let sweep: Double
    /// A panorama's height on a cylinder of radius 1; nil for a 360° photo, which is a sphere.
    let height: Double?

    var isSphere: Bool { height == nil }

    init(ratio: Double, isSphere: Bool) {
        sweep = WideWorldRules.sweep(ratio: ratio, isSphere: isSphere)
        // As far around as it is wide, so nothing is stretched.
        height = isSphere ? nil : sweep / ratio
    }

    /// The camera's vertical field of view in degrees. For a panorama it is just small enough that the photo
    /// fills the screen in the middle, whatever the screen's shape, so bands never show above or below.
    /// `zoom` makes everything that many times larger.
    func verticalFOV(aspect: Double, zoom: Double = 1) -> Double {
        var half = tan(SphereMath.verticalFOV(requested: SphereMath.defaultFOV, aspect: aspect) * .pi / 360)
        if let height {
            half = height / 2 * 0.998
            // A short panorama on a wide screen: its ends must not show either.
            if aspect > 0, sweep < .pi { half = min(half, tan(sweep / 2) / aspect * 0.998) }
        }
        return 2 * atan(half / zoom) * 180 / .pi
    }

    /// How far a pinch goes. Out, both kinds go as far as a 360° photo in the Viewer; a panorama then has night above
    /// and below it, but never past its ends.
    func zoomRange(aspect: Double) -> ClosedRange<Double> {
        var widest = tan(SphereMath.verticalFOV(requested: SphereMath.maxFOV, aspect: aspect) * .pi / 360)
        if !isSphere, aspect > 0, sweep < .pi { widest = min(widest, tan(sweep / 2) / aspect * 0.998) }
        return min(1, tan(verticalFOV(aspect: aspect) * .pi / 360) / widest)...(isSphere ? 4 : 6)
    }

    /// How far a panorama can be looked up and down, in degrees, where not all of its height is on screen. Nil for a
    /// 360° photo, which has no such end.
    func pitchLimit(aspect: Double, zoom: Double = 1) -> Double? {
        height.map { max(0, atan($0 / 2 * 0.998) * 180 / .pi - verticalFOV(aspect: aspect, zoom: zoom) / 2) }
    }

    /// The horizontal field of view in degrees that goes with `verticalFOV` on a screen `aspect` wide.
    func horizontalFOV(aspect: Double, zoom: Double = 1) -> Double {
        2 * atan(tan(verticalFOV(aspect: aspect, zoom: zoom) * .pi / 360) * aspect) * 180 / .pi
    }

    /// How far the view may turn from the middle, in degrees, before the screen would pass an end of the photo.
    /// Nil for a 360° photo, which goes around.
    func yawLimit(aspect: Double, zoom: Double = 1) -> Double? {
        isSphere ? nil : max(0, (sweep * 180 / .pi - horizontalFOV(aspect: aspect, zoom: zoom)) / 2)
    }

    /// The frame the whole photo would have if it lay flat on a screen of `size`, lined up with the view in
    /// the middle. The photo leaves for All photos from there. `crop` places a 360° photo's picture.
    func flatFrame(yaw: Double, pitch: Double, zoom: Double = 1, size: CGSize, crop: SphereCrop?) -> CGRect {
        let aspect = size.height > 0 ? size.width / size.height : 1
        let fov = verticalFOV(aspect: aspect, zoom: zoom)
        if let height {
            let perUnit = size.height / (2 * tan(fov * .pi / 360))
            return CGRect(x: size.width / 2 - (yaw * .pi / 180 + sweep / 2) * perUnit,
                          y: (size.height - height * perUnit) / 2 + tan(pitch * .pi / 180) * perUnit,
                          width: sweep * perUnit, height: height * perUnit)
        }
        let perDegree = size.height / fov
        let crop = crop ?? .full(width: 2, height: 1)
        return CGRect(x: size.width / 2 + (crop.leftLongitude - yaw) * perDegree,
                      y: size.height / 2 + (pitch - crop.topLatitude) * perDegree,
                      width: (crop.rightLongitude - crop.leftLongitude) * perDegree,
                      height: (crop.topLatitude - crop.bottomLatitude) * perDegree)
    }
}

extension SphereCrop {
    /// A guess at what a 360° photo's picture covers from its shape alone, for showing it before the original
    /// (which says so exactly) has arrived: centered, and 2:1 when it covers everything.
    nonisolated static func estimate(ratio: Double) -> SphereCrop {
        let width = 3600, height = 1800
        guard ratio.isFinite, ratio > 0 else { return .full(width: width, height: height) }
        let covered = ratio >= 2
            ? (width, max(1, Int(Double(width) / ratio)))
            : (max(1, Int(Double(height) * ratio)), height)
        return SphereCrop(fullWidth: width, fullHeight: height, croppedWidth: covered.0, croppedHeight: covered.1,
                          left: (width - covered.0) / 2, top: (height - covered.1) / 2)
    }
}

/// Where you look on the Wide world page. The phone's turn and the finger's drag add up.
///
/// Angles are in degrees: a positive yaw looks to the right, a positive pitch looks up. The phone counts by how
/// far it has turned since its last reading (the anchor), so a drag, a momentum and an edge all move the anchor
/// with them: after turning on past an end, turning back moves the view at once.
nonisolated struct WideWorldTurning: Equatable, Sendable {
    /// Within this many degrees of a panorama's end the turn slows down, and never quite arrives.
    static let softZone = 4.0
    /// How quickly momentum dies: its speed falls to about a third in this many seconds.
    static let momentumTime = 0.3
    /// Momentum slower than this many degrees a second is over.
    static let restingSpeed = 1.0
    static let maximumSpeed = 360.0

    private(set) var yaw = 0.0
    private(set) var pitch = 0.0
    /// How far from the middle a panorama turns; nil goes all the way around.
    private(set) var limit: Double?
    /// A 360° photo looks up and down freely, a panorama only as far as `pitchLimit`.
    private(set) var followsPitch = false
    private(set) var pitchLimit = 0.0
    private var anchor: PhoneAngles?
    private var velocity = SIMD2<Double>.zero

    var isCoasting: Bool { velocity != .zero }

    init(limit: Double? = nil, followsPitch: Bool = false, yaw: Double = 0, pitch: Double = 0) {
        self.limit = limit
        self.followsPitch = followsPitch
        look(yaw: yaw, pitch: pitch)
    }

    /// Looks straight at a direction, within the limits.
    mutating func look(yaw newYaw: Double, pitch newPitch: Double) {
        yaw = limit.map { min($0, max(-$0, newYaw)) } ?? SphereMath.wrapYaw(newYaw)
        pitch = bounded(newPitch)
    }

    private func bounded(_ pitch: Double) -> Double {
        followsPitch ? SphereMath.clampPitch(pitch) : min(pitchLimit, max(-pitchLimit, pitch))
    }

    /// The screen changed shape, or the zoom changed, and with it how far a panorama can turn.
    mutating func setLimit(_ newLimit: Double?, pitch newPitchLimit: Double = 0) {
        limit = newLimit
        pitchLimit = newPitchLimit
        look(yaw: yaw, pitch: pitch)
    }

    /// Turns by an amount, slowing down softly into a panorama's ends.
    mutating func turn(yaw dYaw: Double, pitch dPitch: Double) {
        if let limit {
            yaw = Self.approach(yaw, by: dYaw, limit: limit)
        } else {
            yaw = SphereMath.wrapYaw(yaw + dYaw)
        }
        pitch = bounded(pitch + dPitch)
    }

    /// The photo follows the finger: dragging it to the left shows what is to the right.
    mutating func drag(dx: Double, dy: Double, degreesPerPoint: Double) {
        turn(yaw: -dx * degreesPerPoint, pitch: dy * degreesPerPoint)
    }

    /// Lets go of a drag at `vx`, `vy` points a second.
    mutating func fling(vx: Double, vy: Double, degreesPerPoint: Double) {
        func capped(_ v: Double) -> Double { min(Self.maximumSpeed, max(-Self.maximumSpeed, v)) }
        velocity = SIMD2(capped(-vx * degreesPerPoint), followsPitch || pitchLimit > 0 ? capped(vy * degreesPerPoint) : 0)
        if simd_length(velocity) < Self.restingSpeed { velocity = .zero }
    }

    /// Moves the momentum on by `seconds`.
    mutating func coast(seconds: Double) {
        guard isCoasting, seconds > 0 else { return }
        let decay = exp(-seconds / Self.momentumTime)
        // The distance covered while the speed falls, so any frame rate ends up in the same place.
        let step = velocity * (Self.momentumTime * (1 - decay))
        turn(yaw: step.x, pitch: step.y)
        velocity *= decay
        if simd_length(velocity) < Self.restingSpeed { velocity = .zero }
    }

    mutating func stop() { velocity = .zero }

    /// A new reading of where the phone points. The first one after `releasePhone` only sets the anchor.
    mutating func phone(_ angles: PhoneAngles) {
        if let anchor {
            turn(yaw: SphereMath.wrapYaw(angles.heading - anchor.heading), pitch: angles.pitch - anchor.pitch)
        }
        anchor = angles
    }

    /// Forgets the anchor, so the next reading starts again from the view as it is.
    mutating func releasePhone() { anchor = nil }

    struct PhoneAngles: Equatable, Sendable {
        var heading: Double
        var pitch: Double

        init(heading: Double, pitch: Double) {
            self.heading = heading
            self.pitch = pitch
        }

        /// From the camera-to-scene rotation (see `SphereMath.gyroView`). The heading comes from the screen's
        /// right-hand side, which stays level while the phone tips up or down. Nil when the phone is rolled so
        /// far that there is no heading to read.
        init?(view: simd_double3x3) {
            let right = view * SIMD3(1, 0, 0)
            guard hypot(right.x, right.z) > 0.3 else { return nil }
            let forward = view * SIMD3(0, 0, -1)
            self.init(heading: atan2(right.z, right.x) * 180 / .pi,
                      pitch: asin(min(1, max(-1, forward.y))) * 180 / .pi)
        }
    }

    /// `value` moved by `delta` toward one of the ends at ±`limit`. Away from an end it moves freely.
    static func approach(_ value: Double, by delta: Double, limit: Double) -> Double {
        if delta < 0 { return -approach(-value, by: -delta, limit: limit) }
        var gap = max(0, limit - value)
        var rest = delta
        if gap > softZone {
            let free = min(rest, gap - softZone)
            gap -= free
            rest -= free
        }
        if rest > 0 { gap *= exp(-rest / softZone) }
        return max(-limit, limit - gap)
    }
}

/// The strip at the foot of the Wide world page: the whole photo, with a window where you look.
nonisolated struct WideWorldStrip: Equatable, Sendable {
    /// The longitude at the picture's left edge and how many degrees the picture covers.
    let start: Double
    let span: Double
    /// A picture all the way around: the window leaves one side and comes back on the other.
    var wraps: Bool { span >= 359 }

    init(wall: WideWorldWall, crop: SphereCrop?) {
        if wall.isSphere {
            let crop = crop ?? .full(width: 2, height: 1)
            start = crop.leftLongitude
            span = crop.rightLongitude - crop.leftLongitude
        } else {
            span = wall.sweep * 180 / .pi
            start = -span / 2
        }
    }

    /// The window on a picture `width` points wide: one piece, or two while it straddles the ends of a full turn.
    func windows(yaw: Double, horizontalFOV: Double, width: Double) -> [ClosedRange<Double>] {
        guard span > 0, width > 0 else { return [] }
        let size = min(1, horizontalFOV / span) * width
        var left = (yaw - start) / span * width - size / 2
        if !wraps {
            left = min(width - size, max(0, left))
            return [left...(left + size)]
        }
        left = left.truncatingRemainder(dividingBy: width)
        if left < 0 { left += width }
        guard left + size > width else { return [left...(left + size)] }
        return [left...(left + size), (left - width)...(left - width + size)]
    }

    /// How far a drag of `dx` points on the picture turns the view.
    func degrees(forDrag dx: Double, width: Double) -> Double { width > 0 ? dx / width * span : 0 }
}

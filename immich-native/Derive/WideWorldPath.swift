import CoreGraphics
import Foundation

/// The path on All places: one ring for each visit along a winding path of light, smaller and smaller toward the
/// horizon. `position` is where you are on it: 0 at the newest visit, 1 at the one before. Everything here is pure.
/// Measured on the mockup's phone, 390 × 844 points.
nonisolated struct WideWorldPath: Equatable, Sendable {
    /// How far the finger goes from one visit to the next, in points.
    static let step = 250.0
    /// How many visits can be seen ahead.
    static let reach = 11
    /// Rings nearer than this are live scenes that turn; farther ones are pictures of them.
    static let liveReach = 1.25
    /// How far a visit's ring has turned when it is farther away than `liveReach`, in degrees per visit.
    private static let turn = 17.0

    let size: CGSize
    let count: Int

    /// The ring in front has this radius.
    var radius: Double { min(size.width * 122 / 390, size.height * 122 / 844) }
    /// How far apart a visit's photos stand side by side: on a phone the next one just shows at the edge.
    var sideStep: Double { radius * 2.36 }
    private var winding: Double { min(max(1, size.width / 390), 1.9) }

    /// Perspective: how large something `ahead` visits away is.
    static func scale(_ ahead: Double) -> Double { 1 / max(0.05, 1 + 0.62 * ahead) }

    /// How far to the side the path runs at a visit, in points up close.
    private static func bend(_ index: Double) -> Double { 105 * sin(index * 2.3) + 45 * sin(index * 0.7) }

    /// Between visits the path runs straight across, easing at both ends so that it doesn't break at them.
    private static func side(at place: Double) -> Double {
        let from = place.rounded(.down), t = place - from
        return bend(from) + (bend(from + 1) - bend(from)) * t * t * (3 - 2 * t)
    }

    private func center(_ place: Double, position: Double) -> CGPoint {
        let scale = Self.scale(place - position)
        return CGPoint(
            x: size.width / 2 + (Self.side(at: place) - Self.side(at: position)) * winding * scale,
            y: size.height * (96 + 424 * scale) / 844)
    }

    func ring(_ index: Int, position: Double) -> WideWorldCamera.Ring {
        WideWorldCamera.Ring(
            center: center(Double(index), position: position),
            radius: radius * Self.scale(Double(index) - position))
    }

    /// The visits on screen, nearest first.
    func visible(position: Double) -> [Int] {
        guard count > 0 else { return [] }
        let first = max(0, Int((position - 0.74).rounded(.up)))
        let last = min(count - 1, Int(position.rounded(.down)) + Self.reach)
        return first <= last ? Array(first...last) : []
    }

    /// Passing you, a ring fades; far away it is lost in the haze.
    static func opacity(_ ahead: Double) -> Double {
        min(1, max(0, ahead < 0 ? 1 + ahead * 1.35 : 1.25 - ahead / 9))
    }

    static func yaw(_ ahead: Double) -> Double { -turn * min(ahead, liveReach) }

    /// The words in front belong to the nearest visit and are gone halfway to the next.
    static func wordsOpacity(_ ahead: Double) -> Double { max(0, 1 - abs(ahead) * 2.4) }

    /// The small name under a ring ahead.
    static func nameOpacity(_ ahead: Double) -> Double {
        min(1, max(0, ahead * 2.4 - 0.6)) * min(1, max(0, (1.9 - ahead) * 2)) * 0.95
    }

    /// The year standing next to its first ring.
    static func yearOpacity(_ ahead: Double) -> Double {
        ahead > 0.5 && ahead < 4.6 ? min(1, max(0, ahead * 2 - 1)) * min(1, max(0, (4.6 - ahead) * 2)) * 0.9 : 0
    }

    /// The path of light from under the ring in front: spots that lie still on the ground while you pass.
    func spots(position: Double) -> [CGRect] {
        guard count > 1 else { return [] }
        let spacing = 0.07
        var spots: [CGRect] = []
        var place = ((position + 0.2) / spacing).rounded(.up) * spacing
        let end = min(Double(count - 1), position + Double(Self.reach))
        while place <= end {
            let scale = Self.scale(place - position), middle = center(place, position: position)
            let width = 11 * scale * radius / 122, height = width * 0.42
            spots.append(
                CGRect(
                    x: middle.x - width / 2, y: middle.y + radius * 0.61 * scale - height / 2, width: width,
                    height: height))
            place += spacing
        }
        return spots
    }

    /// The path scrolls so that it follows the finger: pulled down, the rings come nearer.
    func position(offset: Double) -> Double { Double(max(0, count - 1)) - offset / Self.step }
    func offset(position: Double) -> Double { (Double(max(0, count - 1)) - position) * Self.step }
    /// Scrolling always comes to rest at a visit.
    func resting(offset: Double) -> Double {
        self.offset(position: min(Double(max(0, count - 1)), max(0, position(offset: offset).rounded())))
    }
}

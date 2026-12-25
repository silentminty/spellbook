import SwiftUI

/// Timing rules for the live heroes on Months. The collection-view grid owns the one timer and the crossfade;
/// this holds the constants and the choice of which heroes move.
nonisolated enum HeroClock {
    static let interval: Duration = .seconds(3)
    static let fade: Double = 0.8
    static let maxAnimating = 2

    /// Of the heroes with more than one pick that are on screen, the `maxAnimating` nearest the viewport's center.
    static func nearestCenter(_ heroes: [(id: String, picks: Int, midY: CGFloat)], viewportHeight: CGFloat) -> [String]
    {
        let center = viewportHeight / 2
        return
            heroes
            .filter { $0.picks > 1 && $0.midY > 0 && $0.midY < viewportHeight }
            .map { (id: $0.id, distance: abs($0.midY - center)) }
            .sorted { $0.distance < $1.distance }
            .prefix(maxAnimating)
            .map(\.id)
    }
}

/// A slim four-point star (the hero chip's mark): concave sides pulled toward the middle.
nonisolated struct FourPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let pull = 0.09
        func control(_ dx: Double, _ dy: Double) -> CGPoint {
            CGPoint(x: c.x + dx * rect.width * pull, y: c.y + dy * rect.height * pull)
        }
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: c.y), control: control(1, -1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), control: control(1, 1))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: c.y), control: control(-1, 1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), control: control(-1, -1))
        p.closeSubpath()
        return p
    }
}

enum MosaicParallax {
    /// Sideways shift for a header whose top edge is `minY` points below the viewport's top. Always toward
    /// the trailing side (0…60 pt), so the word never slides off the leading edge; months alternate between a
    /// full and a half-speed drift (`direction` 1 or −1) for a sense of depth. It settles flush at the top.
    static func shift(minY: CGFloat, direction: CGFloat) -> CGFloat {
        min(60, max(0, (direction < 0 ? 0.075 : 0.15) * minY))
    }
}

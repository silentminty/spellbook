import Foundation

nonisolated enum PalettePageLayout {
    static let labelIndex = 12

    static func initialChip(year: Int, today: Date) -> Int {
        year == LocalClock.year(today) ? LocalClock.monthKey(today) % 100 - 1 : 11
    }

    /// The nearest year with photos before (`older`) or after `year`, or nil at that end. No wrapping.
    static func adjacentYear(_ year: Int, in years: [Int], older: Bool) -> Int? {
        older ? years.filter { $0 < year }.max() : years.filter { $0 > year }.min()
    }

    /// Keep the standout first and sample the rest from newest to oldest, including both ends.
    static func photoStrip(for month: SpellPalette.PaintedMonth) -> [Asset] {
        let standout = month.standout.asset
        guard let standoutIndex = month.assets.firstIndex(where: { $0.id == standout.id }) else { return [standout] }
        let remainingCount = month.assets.count - 1
        let sampleCount = min(4, remainingCount)
        let sample = (0..<sampleCount).map { slot in
            let offset = slot * (remainingCount - 1) / max(1, sampleCount - 1)
            return month.assets[offset < standoutIndex ? offset : offset + 1]
        }
        return [standout] + sample
    }
}

/// A hanging fan with a single pivot. On compact screens alternate the lengths so the 44-point
/// targets at the tips have room even when the cards themselves overlap.
nonisolated struct PaletteFanLayout {
    let width: CGFloat
    private let tapRadius: CGFloat = 22

    private var radius: CGFloat { width / 2 - tapRadius }
    private var angleStep: Double { 105 * .pi / 180 / 6 }
    private var staggersTips: Bool { 2 * radius * sin(angleStep / 2) < 2 * tapRadius }

    var chipWidth: CGFloat { min(62, max(43, width * 0.13)) }
    var liftedWidth: CGFloat { min(126, max(84, width * 0.26)) }
    var liftedHeight: CGFloat { liftedWidth * 1.4 }
    var pivot: CGPoint { CGPoint(x: width / 2, y: liftedHeight + 18) }
    var height: CGFloat { pivot.y + radius + tapRadius }
    var liftedCenter: CGPoint { CGPoint(x: pivot.x, y: liftedHeight / 2 + 2) }

    func angle(for chip: Int) -> Double { Double(chip - 6) * angleStep }

    func tip(for chip: Int) -> CGPoint {
        point(at: angle(for: chip), distance: tipRadius(for: chip))
    }

    func cardCenter(for chip: Int, spread: Double) -> CGPoint {
        point(at: angle(for: chip) * spread, distance: (chipHeight(for: chip) / 2) - 8)
    }

    func chipHeight(for chip: Int) -> CGFloat { tipRadius(for: chip) + 22 }

    private func tipRadius(for chip: Int) -> CGFloat {
        staggersTips && !chip.isMultiple(of: 2) ? radius - 35 : radius
    }

    private func point(at angle: Double, distance: CGFloat) -> CGPoint {
        CGPoint(x: pivot.x + distance * sin(angle), y: pivot.y + distance * cos(angle))
    }
}

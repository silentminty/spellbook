import Foundation
import CoreGraphics

nonisolated enum SpinProjector {
    static let slideCount = 56
    static let traySize = CGSize(width: 390, height: 300)
    static let trayBottom: CGFloat = 254

    struct Slide {
        let index: Int
        let depth: CGFloat
        let corners: [CGPoint]
    }

    static func slides(at turn: Double) -> [Slide] {
        (0..<slideCount).map { index in
            let angle = (Double(index) + 0.5 + turn) / Double(slideCount) * 2 * .pi
            let x = cos(angle), y = sin(angle)
            let inner = CGPoint(x: 195 + 116 * x, y: 158 + 50 * y)
            let outer = CGPoint(x: 195 + 176 * x, y: 158 + 77 * y)
            let height = 30 + 6 * y
            return Slide(
                index: index, depth: y,
                corners: [
                    inner, outer, CGPoint(x: outer.x, y: outer.y - height),
                    CGPoint(x: inner.x, y: inner.y - height),
                ])
        }.sorted { $0.depth < $1.depth }
    }

    /// Round across the entire ordered library, including both endpoints. Small libraries repeat days.
    static func dayIndices(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return (0..<slideCount).map {
            Int((Double($0) * Double(count - 1) / Double(slideCount - 1)).rounded())
        }
    }

    /// The slide passing the projector at the back of the tray.
    static func backSlide(at turn: Double) -> Int {
        let index = Int(floor(Double(slideCount) * 0.75 - turn)) % slideCount
        return (index + slideCount) % slideCount
    }

    static func slideFrame(lift: Double) -> CGRect {
        CGRect(x: 166, y: 62 - 26 * lift, width: 58, height: 50)
    }

    /// Aspect fill, placing the focus as close as possible to the anchor. Both are in unit coordinates.
    static func fillRect(
        image: CGSize, in bounds: CGRect, focus: CGPoint = CGPoint(x: 0.5, y: 0.5),
        anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) -> CGRect {
        let scale = max(bounds.width / image.width, bounds.height / image.height)
        let width = image.width * scale, height = image.height * scale
        let x = min(0, max(bounds.width - width, bounds.width * anchor.x - width * focus.x))
        let y = min(0, max(bounds.height - height, bounds.height * anchor.y - height * focus.y))
        return CGRect(x: bounds.minX + x, y: bounds.minY + y, width: width, height: height)
    }

    /// Keep the tray's top-left corner the same distance from the tile's bottom-right corner.
    static func tileTray(_ tile: SpellTileSize, size: CGSize) -> CGRect {
        let scale: CGFloat
        let inset: CGPoint
        switch tile {
        case .large: (scale, inset) = (0.5, CGPoint(x: 190, y: 88))
        case .wide: (scale, inset) = (0.38, CGPoint(x: 144, y: 60))
        case .small: (scale, inset) = (0.36, CGPoint(x: 85, y: 60))
        }
        return CGRect(
            x: size.width - inset.x, y: size.height - inset.y,
            width: traySize.width * scale, height: traySize.height * scale)
    }

    struct Layout {
        let wall: CGRect
        let tray: CGRect
        let beamStart: CGPoint
        let beamHalfWidth: CGFloat

        init(size: CGSize, top: CGFloat, isPad: Bool) {
            let height = max(0, size.height - top)
            let trayWidth = max(0, min(size.width * 0.9, isPad ? 480 : .infinity, height * 0.72))
            let scale = trayWidth / SpinProjector.traySize.width
            let gap = 30 * scale / 0.9
            let available = max(0, height - gap - SpinProjector.trayBottom * scale)
            let wallWidth = max(0, min(size.width - 28, isPad ? 620 : .infinity, available * 362 / 420))
            wall = CGRect(x: (size.width - wallWidth) / 2, y: top, width: wallWidth, height: wallWidth * 420 / 362)
            tray = CGRect(
                x: (size.width - trayWidth) / 2, y: wall.maxY + gap,
                width: trayWidth, height: SpinProjector.traySize.height * scale)
            beamStart = CGPoint(x: tray.midX, y: tray.minY + 40 * scale / 0.9)
            beamHalfWidth = 10 * scale
        }
    }
}

nonisolated enum SpinMotion {
    static let lampOff = 0.1
    /// The photo melting into a blur, which overlaps the start of the tray's run.
    static let melt = 0.3
    static let meltBlur = 30.0
    static let run = 0.8
    /// A plain fade up, where nothing melts (the tile, a late image, Reduce Motion).
    static let lampOn = 0.25
    /// The slide change after the tray stops, in seconds from the moment the slide pops up.
    static let colorChange = 0.2
    static let beamOn = 0.06
    static let sharpen = 0.15
    static let captionOn = 0.4
    static let reveal = 0.55
    static let tickInterval = 0.055

    /// The Home tile's spin has the same steps but is quicker: nobody pushed it, so nobody should wait for it.
    static let tileLampOff = 0.06
    static let tileMelt = 0.2
    /// Soft enough to keep the photo's own colors while the tray runs.
    static let tileBlur = 16.0
    static let tileRun = 0.45
    static let tileColorChange = 0.15
    static let tileSharpen = 0.08
    static let tileReveal = 0.35

    /// Screen-left is positive because the front of the tray moves left as the angle increases.
    static func dragTurn(horizontal: CGFloat, width: CGFloat) -> Double {
        -horizontal / max(1, width) * Double(SpinProjector.slideCount)
    }

    static func direction(horizontal: CGFloat, vertical: CGFloat) -> Double? {
        guard abs(horizontal) >= 20, abs(horizontal) > abs(vertical) else { return nil }
        return horizontal < 0 ? 1 : -1
    }

    static func travel(elapsed: Double, direction: Double, run: Double = run) -> Double {
        let progress = min(1, max(0, elapsed / run))
        let slides = 73 * (1 - pow(1 - progress, 3))
        // If preparation needs longer, keep the tray creeping from the end of its eased turn.
        let waiting = max(0, elapsed - run)
        let ramp = 0.15
        let extra = 12 * (waiting - ramp * (1 - exp(-waiting / ramp)))
        return direction * (slides + extra)
    }

    static func shouldTick(previousSlide: Int, slide: Int, sinceLastTick: Double) -> Bool {
        previousSlide != slide && sinceLastTick >= tickInterval
    }
}

/// What the projector shows. The parts come on one after another when a slide lands.
nonisolated struct SpinStage {
    /// The photo only blurs, so its own colors stay while the tray runs.
    var blur: Double
    var lift: Double
    var beam: Double
    /// How far the beam has got from the slide (0) to the wall (1).
    var reach: Double
    var caption: Double
    /// The tray's slide shows only the photo's color while the tray runs.
    var plainSlide: Bool

    static let lit = SpinStage(blur: 0, lift: 1, beam: 1, reach: 1, caption: 1, plainSlide: false)
    /// The Home tile is smaller, so it needs less blur.
    static let tileMelted = SpinStage(
        blur: SpinMotion.tileBlur, lift: 0, beam: 0, reach: 0, caption: 0, plainSlide: true)
    static let melted = SpinStage(blur: SpinMotion.meltBlur, lift: 0, beam: 0, reach: 0, caption: 0, plainSlide: true)
}

/// One run of the tray.
nonisolated struct SpinRun {
    let start: ContinuousClock.Instant
    let turn: Double
    let direction: Double
    var duration = SpinMotion.run

    func position(at now: ContinuousClock.Instant) -> Double {
        turn + SpinMotion.travel(elapsed: start.duration(to: now).seconds, direction: direction, run: duration)
    }
}

nonisolated extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

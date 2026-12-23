import CoreGraphics
import Foundation

/// The By heart page's measurements, timing, swipe decision and words. Everything here is pure, so each rule has a
/// test. Measurements are the spec's, for a 390 × 844 pt screen, and scale with the frame.
nonisolated enum ByHeartPage {
    // MARK: Layout

    /// The frame and what sits under it.
    struct Layout: Equatable {
        /// Where the frame sits, in the page's own coordinates.
        let frame: CGRect
        /// The photo inside the frame, in the frame's own coordinates.
        let photo: CGRect
        /// The frame's size relative to the 362 × 540 pt design.
        let scale: CGFloat
        /// The heart's center.
        let heart: CGPoint
        /// Where the date starts, centered on the frame.
        let captionTop: CGFloat

        static let designFrame = CGSize(width: 362, height: 540)
        static let frameInset: CGFloat = 14
        static let heartSize: CGFloat = 30
        static let heartGap: CGFloat = 12
        /// The room under the heart for the date and its line.
        static let captionGap: CGFloat = 14
        static let captionHeight: CGFloat = 66
        static let cornerRadius: CGFloat = 30
        static let photoRadius: CGFloat = 17
        /// The widest the frame grows on an iPad.
        static let padMaxWidth: CGFloat = 620
        static let minimumScale: CGFloat = 0.4

        /// `size` is the room between the top of the page and the bottom bar; `top` is where the frame starts.
        init(size: CGSize, top: CGFloat, isPad: Bool) {
            let design = Self.designFrame
            let below = Self.heartGap + Self.heartSize + Self.captionGap + Self.captionHeight
            let byHeight = (size.height - top - below) / design.height
            let byWidth = (size.width - 28) / design.width
            let largest = isPad ? Self.padMaxWidth / design.width : 1
            let scale = max(Self.minimumScale, min(byHeight, byWidth, largest))
            let frame = CGRect(x: (size.width - design.width * scale) / 2, y: top,
                               width: design.width * scale, height: design.height * scale)
            self.scale = scale
            self.frame = frame
            let inset = Self.frameInset * scale
            photo = CGRect(x: inset, y: inset, width: frame.width - 2 * inset, height: frame.height - 2 * inset)
            heart = CGPoint(x: frame.midX, y: frame.maxY + Self.heartGap + Self.heartSize / 2)
            captionTop = frame.maxY + Self.heartGap + Self.heartSize + Self.captionGap
        }

        /// The layout that keeps the frame clear of the button in the page's top right corner: the frame starts near the
        /// top of a wide iPad page, with the button beside it, and 8 pt under the button everywhere else.
        static func clearing(button: CGFloat, margin: CGFloat, size: CGSize, isPad: Bool) -> Layout {
            if isPad {
                let beside = Layout(size: size, top: 12, isPad: true)
                if beside.frame.maxX + 8 <= size.width - margin - button { return beside }
            }
            return Layout(size: size, top: button + 8, isPad: isPad)
        }
    }

    // MARK: Colors

    /// The two ends of the frame's diagonal gradient, as 0xRRGGBB, taken from a decoded thumbhash: the upper left and
    /// the lower right of the photo, each held close to the photo's average so the frame never clashes with it.
    /// Without a thumbhash a quiet neutral pair stands in.
    static func frameColors(from image: Thumbhash.RGBA?) -> (UInt32, UInt32) {
        guard let image, image.width > 0, image.height > 0, image.pixels.count >= image.width * image.height * 4 else {
            return (0x6F7783, 0x2E3239)
        }
        func average(_ columns: Range<Int>, _ rows: Range<Int>) -> (Double, Double, Double) {
            var sum = (0.0, 0.0, 0.0)
            var count = 0.0
            for y in rows {
                for x in columns {
                    let i = (y * image.width + x) * 4
                    sum.0 += Double(image.pixels[i]); sum.1 += Double(image.pixels[i + 1]); sum.2 += Double(image.pixels[i + 2])
                    count += 1
                }
            }
            guard count > 0 else { return (0, 0, 0) }
            return (sum.0 / count, sum.1 / count, sum.2 / count)
        }
        let halfWidth = max(1, image.width / 2), halfHeight = max(1, image.height / 2)
        let upperLeft = average(0..<halfWidth, 0..<halfHeight)
        let lowerRight = average((image.width - halfWidth)..<image.width, (image.height - halfHeight)..<image.height)
        let overall = average(0..<image.width, 0..<image.height)
        func mix(_ part: (Double, Double, Double), darker: Double) -> UInt32 {
            func channel(_ a: Double, _ b: Double) -> UInt32 {
                UInt32(min(255, max(0, (a * 0.7 + b * 0.3) * darker).rounded()))
            }
            return channel(part.0, overall.0) << 16 | channel(part.1, overall.1) << 8 | channel(part.2, overall.2)
        }
        return (mix(upperLeft, darker: 1.0), mix(lowerRight, darker: 0.62))
    }

    // MARK: Words

    struct Caption: Equatable {
        /// "October 5, 2019" (the page sets it in lowercase).
        let title: String
        /// "Saturday · Banff · 7 years ago"; no place when the photo has none.
        let detail: String
        /// "Favorite, Saturday, October 5, 2019, Banff".
        let accessibility: String
    }

    static func caption(for asset: Asset, today: Date) -> Caption {
        let date = asset.localDate
        let weekday = LocalClock.string(date, .weekdayLong)
        let title = LocalClock.string(date, .dateLong)
        let place = asset.city.flatMap { $0.isEmpty ? nil : $0 }
        let detail = [weekday, place, SpellSubtitle.spinAge(date, today: today)].compactMap { $0 }.joined(separator: " · ")
        let label = [asset.isVideo ? "Favorite video" : "Favorite", weekday, title, place].compactMap { $0 }.joined(separator: ", ")
        return Caption(title: title, detail: detail, accessibility: label)
    }
}

/// The arrival's timing, the spreading color and the swipe's decision.
nonisolated enum ByHeartMotion {
    // Timing, from letting go.
    static let slideDuration = 0.35
    /// The photo stands grey for a moment before the heart beats.
    static let hold = 0.10
    static let colorDuration = 0.7
    /// The date fades in once the color is well under way, over this long.
    static let captionDelay = 0.3
    static let captionDuration = 0.4
    static var colorStart: Double { slideDuration + hold }
    /// About 1.15 seconds from letting go.
    static var arrivalDuration: Double { colorStart + colorDuration }

    // The slide.
    static let slideDistance: CGFloat = 400
    static let tiltPerPoint = 0.012
    static let commitDistance: CGFloat = 50
    /// A flick faster than this moves on, even when it is short.
    static let flickVelocity: CGFloat = 500
    /// Drags that start this close to the screen's edge belong to the swipe back.
    static let edgeInset: CGFloat = 24

    /// The tilt, in degrees, of a photo that sits `x` points off its place.
    static func tilt(at x: CGFloat) -> Double { Double(x) * tiltPerPoint }

    enum Swipe: Equatable { case settle, next, back }

    /// What a finished drag does. A short, slow drag settles back, as does one that is more up and down than sideways,
    /// or toward a side with nothing there. More than 50 pt, or a flick, moves on. Left is the next favorite.
    static func swipe(translation: CGSize, velocity: CGSize, hasNext: Bool, hasBack: Bool) -> Swipe {
        guard abs(translation.width) > abs(translation.height) else { return .settle }
        let flicked = abs(velocity.width) > flickVelocity && abs(translation.width) >= 12
            && (velocity.width < 0) == (translation.width < 0)
        guard abs(translation.width) > commitDistance || flicked else { return .settle }
        if translation.width < 0 { return hasNext ? .next : .settle }
        return hasBack ? .back : .settle
    }

    /// Where the photo sits while a finger drags `width` points. Toward a side with no photo it gives a little
    /// and no more (at most 60 pt), and it never goes past the 400 pt the photos sit apart.
    static func travel(forDrag width: CGFloat, hasNext: Bool, hasBack: Bool) -> CGFloat {
        let hasNeighbor = width < 0 ? hasNext : hasBack
        if hasNeighbor { return max(-slideDistance, min(slideDistance, width)) }
        let resisted = 60 * (1 - exp(-abs(width) / 120))
        return width < 0 ? -resisted : resisted
    }

    /// How long the slide takes from `travel` points to the other side, so a photo already part of the way over
    /// doesn't slow down. Never longer than 0.35 s.
    static func slideTime(from travel: CGFloat) -> Double {
        let left = max(0, 1 - abs(Double(travel)) / Double(slideDistance))
        return max(0.12, slideDuration * left)
    }

    // The spreading color. `progress` runs from 0 (grey) to 1 (all color).

    /// The soft edge's width, and the radius the circle grows to, at the design's size.
    static let edgeWidth: CGFloat = 150
    static let fullRadius: CGFloat = 720
    /// The mask's circle sits at half the photo's width and this fraction of its height.
    static let centerHeight: CGFloat = 1.06

    struct Spread: Equatable {
        /// The circle's radius.
        let radius: CGFloat
        /// Color is solid up to here and fades to nothing at `radius`.
        let solid: CGFloat
    }

    static func spread(progress: Double, scale: CGFloat) -> Spread {
        let radius = fullRadius * CGFloat(min(1, max(0, progress))) * scale
        return Spread(radius: radius, solid: max(0, radius - edgeWidth * scale))
    }

    /// The grey frame is there at the start and gone by `progress` 0.6.
    static func greyFrameOpacity(progress: Double) -> Double { 1 - min(1, max(0, progress / 0.6)) }

    /// The heart is grey until the beat begins, then pink.
    static func heartPinkness(progress: Double) -> Double { min(1, max(0, progress / 0.08)) }

    /// The beat takes the first 35% of the progress: a half sine up to 1.38 times its size and back.
    static func heartScale(progress: Double) -> Double {
        let beat = 0.35
        guard progress > 0, progress < beat else { return 1 }
        return 1 + 0.38 * sin(.pi * progress / beat)
    }

    /// The grey photo: no saturation, 62% brightness, 90% contrast.
    static let greySaturation = 0.0
    static let greyBrightness = 0.62
    static let greyContrast = 0.9
    /// The grey frame's two colors, upper left to lower right.
    static let greyFrame: (UInt32, UInt32) = (0x8A9098, 0x4B5058)
    static let greyHeart: UInt32 = 0x8A9098
    static let pinkHeart: UInt32 = 0xFF5D73
}

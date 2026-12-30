import CoreGraphics
import Foundation

/// The By heart page's frame colors, words, timing and swipe decision. Everything here is pure, so each rule has a
/// test. Where the photos hang is `ByHeartWall`.
nonisolated enum ByHeartPage {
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
                    sum.0 += Double(image.pixels[i]); sum.1 += Double(image.pixels[i + 1]);
                    sum.2 += Double(image.pixels[i + 2])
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
        let detail = [weekday, place, SpellSubtitle.spinAge(date, today: today)].compactMap { $0 }.joined(
            separator: " · ")
        let label = [asset.isVideo ? "Favorite video" : "Favorite", weekday, title, place].compactMap { $0 }.joined(
            separator: ", ")
        return Caption(title: title, detail: detail, accessibility: label)
    }
}

/// The arrival's timing, the spreading color and the swipe's decision.
nonisolated enum ByHeartMotion {
    // Timing, from letting go.
    static let slideDuration = 0.26
    /// The heart beats as soon as the slide ends, and the color spreads.
    static let colorDuration = 0.55
    /// The date fades in once the color is under way, over this long.
    static let captionDelay = 0.1
    static let captionDuration = 0.25
    /// About 0.8 seconds from letting go: the color has a whole wall to cross.
    static var arrivalDuration: Double { slideDuration + colorDuration }
    /// A favorite that arrives without a slide stands grey for a moment before the heart beats.
    static let hold = 0.10

    // The slide.
    static let commitDistance: CGFloat = 50
    /// A flick faster than this moves on, even when it is short.
    static let flickVelocity: CGFloat = 500
    /// Drags that start this close to the screen's edge belong to the swipe back.
    static let edgeInset: CGFloat = 24

    enum Swipe: Equatable { case settle, next, back }

    /// What a finished drag does. A short, slow drag settles back, as does one that is more up and down than sideways,
    /// or toward a side with nothing there. More than 50 pt, or a flick, moves on. Left is the next favorite.
    static func swipe(translation: CGSize, velocity: CGSize, hasNext: Bool, hasBack: Bool) -> Swipe {
        guard abs(translation.width) > abs(translation.height) else { return .settle }
        let flicked =
            abs(velocity.width) > flickVelocity && abs(translation.width) >= 12
            && (velocity.width < 0) == (translation.width < 0)
        guard abs(translation.width) > commitDistance || flicked else { return .settle }
        if translation.width < 0 { return hasNext ? .next : .settle }
        return hasBack ? .back : .settle
    }

    /// Where the wall sits while a finger drags `width` points. Toward a side with no wall it gives a little
    /// and no more (at most 60 pt), and it never goes past `distance`, how far apart the walls hang.
    static func travel(forDrag width: CGFloat, distance: CGFloat, hasNext: Bool, hasBack: Bool) -> CGFloat {
        let hasNeighbor = width < 0 ? hasNext : hasBack
        if hasNeighbor { return max(-distance, min(distance, width)) }
        let resisted = 60 * (1 - exp(-abs(width) / 120))
        return width < 0 ? -resisted : resisted
    }

    /// How long the slide takes from `travel` points to the other side, so a wall already part of the way over
    /// doesn't slow down. Never longer than `slideDuration`.
    static func slideTime(from travel: CGFloat, distance: CGFloat) -> Double {
        let left = max(0, 1 - abs(Double(travel)) / Double(max(1, distance)))
        return max(0.12, slideDuration * left)
    }

    // The spreading color. `progress` runs from 0 (grey) to 1 (all color).

    /// The soft edge of the wall's spreading color.
    static let edgeWidth: CGFloat = 170

    struct Spread: Equatable {
        /// The circle's radius.
        let radius: CGFloat
        /// Color is solid up to here and fades to nothing at `radius`.
        let solid: CGFloat
    }

    /// The color spreading from the heart. At 1 the circle's solid part reaches `reach`, the farthest corner, so nothing
    /// is left to cover.
    static func spread(progress: Double, reach: CGFloat, edge: CGFloat = edgeWidth) -> Spread {
        let radius = (reach + edge) * CGFloat(min(1, max(0, progress)))
        return Spread(radius: radius, solid: max(0, radius - edge))
    }

    /// The heart is grey until the beat begins, then pink.
    static func heartPinkness(progress: Double) -> Double { min(1, max(0, progress / 0.08)) }

    /// The beat is a half sine up to `peak` times the heart's size and back, over the first part (`beat`) of the
    /// progress. On the page that is 60%, about a quarter of a second, so the short arrival still shows a beat.
    static func heartScale(progress: Double, peak: Double = 1.38, beat: Double = 0.6) -> Double {
        guard progress > 0, progress < beat else { return 1 }
        return 1 + (peak - 1) * sin(.pi * progress / beat)
    }

    /// How bright the grey wall is.
    static let greyBrightness = 0.62
    /// How long two photos take to trade places, and the heart its beat for that.
    static let tradeDuration = 0.45
    static let greyHeart: UInt32 = 0x8A9098
    static let pinkHeart: UInt32 = 0xFF5D73

    // The Home tile's arrival, each time the app is opened.

    /// The old photo fades into the new one, grey, over this long.
    static let tileFadeDuration = 0.35
    /// Then the color spreads from the title block's heart over the whole tile.
    static let tileColorDuration = 0.85
    /// The tile's heart is smaller, so it beats bigger.
    static let tileHeartPeak = 1.6
    /// The soft edge of the tile's spreading color.
    static let tileEdgeWidth: CGFloat = 110
    /// The tile's grey photo: no saturation, 66% brightness, 95% contrast.
    static let tileGreySaturation = 0.0
    static let tileGreyBrightness = 0.66
    static let tileGreyContrast = 0.95
    /// How long the tile waits for a photo that hasn't loaded, before the color spreads over its stand-in.
    static let tileImageWait = 0.8

    static func tileHeartScale(progress: Double) -> Double {
        heartScale(progress: progress, peak: tileHeartPeak, beat: 0.35)
    }

    /// The tile's heart turns pink as it beats, and is back to the color of the other tiles' icons at the end.
    static func tileHeartPinkness(progress: Double) -> Double {
        min(heartPinkness(progress: progress), min(1, max(0, (1 - progress) / 0.4)))
    }

    /// The distance from `center` to the farthest corner of a tile of `size`: the color has to reach it.
    static func reach(from center: CGPoint, in size: CGSize) -> CGFloat {
        let dx = max(center.x, size.width - center.x), dy = max(center.y, size.height - center.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    static func tileSpread(progress: Double, reach: CGFloat) -> Spread {
        spread(progress: progress, reach: reach, edge: tileEdgeWidth)
    }
}

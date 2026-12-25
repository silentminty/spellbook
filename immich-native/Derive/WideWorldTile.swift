import Foundation

/// Rules for the Wide world tile on Home: its words, and how its photo slowly turns. Everything here is pure.
nonisolated enum WideWorldTile {
    /// "Grand Canyon, 2019", or the month and year when the photo has no location.
    static func line(for asset: Asset, place: String? = nil) -> String {
        guard let place = place ?? WideWorldRules.placeName(asset) else {
            return LocalClock.string(asset.localDate, .monthLongYear)
        }
        return "\(place), \(LocalClock.year(asset.localDate))"
    }

    static func label(line: String?) -> String {
        SpellID.wideWorld.title + (line.map { ": \($0)" } ?? "")
    }

    /// How the photo lies on the tile, and where it is after turning for a while. Sizes are in points.
    struct Motion: Equatable, Sendable {
        /// The part of a 360° photo's height that gets the height a panorama has as a whole.
        static let sphereBand = 0.41

        /// The whole photo. It is centered on the middle of the photo, top to bottom.
        let photoWidth: Double
        let photoHeight: Double
        let viewWidth: Double
        /// Whether the photo goes around: two copies side by side, which only a whole 360° photo can do without a seam.
        /// Otherwise it turns back at its ends.
        let wraps: Bool
        /// Points a second.
        let speed: Double

        /// - Parameters:
        ///   - ratio: The photo's width divided by its height.
        ///   - height: The tile's height, which an iPad may stretch.
        init(size: SpellTileSize, width: Double, height: Double, ratio: Double, isSphere: Bool) {
            let design: (photo: Double, tile: Double, speed: Double) =
                switch size {
                case .large: (300, 204, 16)
                case .wide: (210, 104, 11)
                case .small: (230, 160, 12)
                }
            // A cropped 360° photo doesn't join up with itself, so it is treated as a panorama.
            wraps = isSphere && abs(ratio - 2) < 0.02
            let ratio = ratio.isFinite && ratio > 0 ? ratio : 1
            let band = wraps ? Self.sphereBand : 1
            // A photo narrower than the tile at the usual height grows until it fills it.
            let shown = max(design.photo * max(1, height / design.tile), width * band / ratio)
            photoHeight = shown / band
            photoWidth = photoHeight * ratio
            viewWidth = width
            speed = design.speed
        }

        /// How far the photo moves before it turns back, or comes round to where it started.
        var travel: Double { max(0, wraps ? photoWidth : photoWidth - viewWidth) }
        /// Seconds for `travel`.
        var duration: Double { travel / speed }
        /// Seconds until the movement repeats.
        var cycle: Double { wraps ? duration : duration * 2 }
        /// Where the photo's left edge is when the middle of the photo is in the middle of the tile.
        var middle: Double { min(0, (viewWidth - photoWidth) / 2) }
        /// How long into the movement the middle shows, which is where it starts.
        var start: Double { -middle / speed }

        /// Where the photo's left edge is after `elapsed` seconds of turning, counted from the left end.
        func offset(at elapsed: Double) -> Double {
            guard cycle > 0 else { return middle }
            let time = elapsed.truncatingRemainder(dividingBy: cycle)
            return -speed * (time <= duration ? time : cycle - time)
        }
    }
}

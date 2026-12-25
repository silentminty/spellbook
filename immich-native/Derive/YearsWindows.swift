import CoreGraphics
import Foundation

/// The Years ago today tile with the years inside each other: one year's photo fills the tile, and inside it a window
/// shows the year before, which holds the year before that. A position counts in years from the newest, and `ahead`
/// is how many years behind that position a photo is (negative once you have fallen past it). Everything here is pure.
nonisolated struct YearsWindows: Equatable, Sendable {
    /// A window next to the one around it.
    static let usualRatio = 0.46
    /// Words so large that a window would be smaller than this are covered after all.
    static let smallestRatio = 0.2
    /// How many windows are inside the photo that fills the tile.
    static let deepest = 3
    /// Room between the largest window and the words, or the tile's edge.
    static let gap = 6.0
    /// How far the finger goes for one year, as a share of the tile's width.
    private static let dragShare = 0.7
    /// How far a drag past either end gives, in years.
    private static let give = 0.12

    let tile: CGSize
    /// The size of each window next to the one around it.
    let ratio: Double
    /// Every window shrinks toward this point.
    let point: CGPoint

    /// `words` is the room the title takes in the bottom leading corner. The windows lie toward the upper right (on
    /// the short wide tile, beside the words), and move or shrink as far as they must to stay clear of them.
    init(tile: CGSize, size: SpellTileSize, words: CGSize) {
        let width = max(1, tile.width)
        let height = max(1, tile.height)
        var x = width * 0.86
        var y = height * (size == .large ? 0.3 : size == .wide ? 0.5 : 0.28)
        let ratio: Double
        if size == .wide {
            let clear = words.width + Self.gap
            ratio = Self.ratio(fitting: (width - Self.gap - clear) / width)
            let left = min(max(x * (1 - ratio), clear), width - Self.gap - ratio * width)
            x = left / (1 - ratio)
        } else {
            // The lowest a window may reach.
            let clear = height - words.height - Self.gap
            ratio = Self.ratio(fitting: (clear - Self.gap) / height)
            let top = max(Self.gap, min(y * (1 - ratio), clear - ratio * height))
            y = top / (1 - ratio)
        }
        self.tile = CGSize(width: width, height: height)
        self.ratio = ratio
        point = CGPoint(x: x, y: y)
    }

    private static func ratio(fitting room: Double) -> Double { min(usualRatio, max(smallestRatio, room)) }

    // MARK: A photo

    struct Window: Equatable, Sendable {
        let scale: Double
        let frame: CGRect
        /// Corner radius on screen.
        let corner: Double
        /// Width of the white edge on screen. The photo that fills the tile has none.
        let edge: Double
        let opacity: Double
    }

    func window(ahead: Double) -> Window {
        let scale = pow(ratio, ahead)
        // One year past, the next photo covers this one; past the deepest window a photo fades out.
        let opacity = ahead <= -1 ? 0 : min(1, max(0, Double(Self.deepest + 1) - ahead))
        return Window(
            scale: scale,
            frame: CGRect(
                x: point.x * (1 - scale), y: point.y * (1 - scale),
                width: tile.width * scale, height: tile.height * scale),
            corner: max(2, 26 * sqrt(scale)),
            edge: ahead > 0 ? 1.5 * min(1, 2 * scale) : 0,
            opacity: opacity)
    }

    /// How far behind `position` the year at `index` is. The newest never shrinks into a window: pulled past that
    /// end, only the windows in it give, so the tile has no hole.
    static func ahead(of index: Int, at position: Double) -> Double {
        let ahead = Double(index) - position
        return index == 0 ? min(0, ahead) : ahead
    }

    // MARK: Moving

    /// Where you are while the finger is down, having started at the year `index`. Right is back in time, one year at
    /// most, with a small give where there is no year left.
    static func position(dragging width: Double, from index: Int, count: Int, tileWidth: Double) -> Double {
        let part = min(1, max(-1, width / max(1, tileWidth * dragShare)))
        let next = index + (part > 0 ? 1 : -1)
        return Double(index) + part * (next >= 0 && next < count ? 1 : give)
    }

    /// The year the words are about: it changes halfway between two.
    static func shown(at position: Double, count: Int) -> Int {
        min(max(0, count - 1), max(0, Int(position.rounded())))
    }

    // MARK: Photos

    /// The years with a photo on the tile: the newer one you can come back out to, the front one, its windows, and
    /// the window that appears during a swipe.
    static func indices(around front: Int, count: Int) -> Range<Int> {
        let lower = max(0, min(front - 1, count))
        return lower..<max(lower, min(count, front + deepest + 2))
    }

    /// The photos a swipe brings to fill the tile are loaded that large beforehand; deeper ones are thumbnails.
    static func isSharp(_ index: Int, front: Int) -> Bool { abs(index - front) <= 1 }

    /// The longest side, in pixels, of a photo of this shape (width over height) that fills the tile.
    static func pixels(ratio: Double, tile: CGSize, displayScale: Double) -> Int {
        let ratio = ratio > 0 ? ratio : 1
        let height = max(tile.height, tile.width / ratio)
        return Int((height * max(1, ratio) * displayScale).rounded(.up))
    }
}

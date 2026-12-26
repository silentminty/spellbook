import CoreGraphics

/// Where a photo is while it travels between a Home tile and the page it opens, in the window's coordinates.
nonisolated struct TileFlightPlace: Equatable {
    /// The opening the photo shows through: the tile, a frame, the screen.
    var opening: CGRect
    /// The whole picture. It covers the opening.
    var picture: CGRect
    var corner: CGFloat = 0
    /// How many points at the bottom melt into what is behind.
    var melt: CGFloat = 0
    /// What travels along in front of the photo (Spin's tray).
    var companion: CGRect?

    /// `amount` of the way to `end`. The picture keeps its shape and covers the opening all the way, because every edge
    /// moves in a straight line.
    func moved(_ amount: Double, to end: TileFlightPlace) -> TileFlightPlace {
        TileFlightPlace(
            opening: Self.mix(opening, end.opening, amount), picture: Self.mix(picture, end.picture, amount),
            corner: corner + (end.corner - corner) * amount, melt: melt + (end.melt - melt) * amount,
            companion: companion.flatMap { from in end.companion.map { Self.mix(from, $0, amount) } })
    }

    /// Where `rect`, stuck to the picture here, is once the picture has moved to `other`.
    func carry(_ rect: CGRect, to other: TileFlightPlace) -> CGRect {
        let scale = other.picture.width / max(1, picture.width)
        return CGRect(
            x: other.picture.minX + (rect.minX - picture.minX) * scale,
            y: other.picture.minY + (rect.minY - picture.minY) * scale,
            width: rect.width * scale, height: rect.height * scale)
    }

    static func mix(_ a: CGRect, _ b: CGRect, _ amount: Double) -> CGRect {
        CGRect(
            x: a.minX + (b.minX - a.minX) * amount, y: a.minY + (b.minY - a.minY) * amount,
            width: a.width + (b.width - a.width) * amount, height: a.height + (b.height - a.height) * amount)
    }

    /// Slow at both ends.
    static func eased(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    /// 0 until `start`, 1 from `end` on.
    static func part(_ t: Double, from start: Double, to end: Double) -> Double {
        min(1, max(0, (t - start) / (end - start)))
    }
}

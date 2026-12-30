import CoreGraphics

/// Where the photos of a By heart wall hang: one large favorite with its heart and date, and smaller ones around it that
/// run off the page's edges. Everything here is pure. Spec: `docs/spells/by-heart.md`, "The wall".
///
/// Coordinates are the page's own, inside the safe area; photos near an edge reach past it.
nonisolated struct ByHeartWall: Equatable {
    /// The most small favorites a wall holds. A page that shows fewer uses the first ones.
    static let mostOthers = 14

    /// The room outside the safe area, which the photos at the edges fill.
    struct Outside: Equatable {
        var top: CGFloat = 0
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
    }

    /// One framed photo.
    struct Place: Equatable {
        let frame: CGRect
        /// The frame's width around the photo.
        let inset: CGFloat
        let radius: CGFloat
        let photoRadius: CGFloat

        var photo: CGRect { frame.insetBy(dx: inset, dy: inset) }
    }

    let large: Place
    /// In the order of the wall's favorites.
    let others: [Place]
    /// The heart's center.
    let heart: CGPoint
    let captionTop: CGFloat
    let captionWidth: CGFloat

    static let heartSize: CGFloat = 30
    static let heartGap: CGFloat = 12
    static let captionGap: CGFloat = 10
    static let captionHeight: CGFloat = 66
    /// From the large frame to the end of its caption.
    static let below = heartGap + heartSize + captionGap + captionHeight
    /// The bottom bar and the gap above it.
    static let barHeight: CGFloat = 62

    /// Photos stand in columns beside the large one on a page that is wider than tall, and otherwise in a row above it,
    /// a row below it, and at its sides.
    static func hasColumns(_ size: CGSize) -> Bool { size.width > size.height * 1.05 }
    static func isCompact(_ size: CGSize) -> Bool { min(size.width, size.height) < 500 }

    /// How many small favorites the page has places for.
    static func capacity(_ size: CGSize) -> Int { hasColumns(size) ? 14 : isCompact(size) ? 10 : 13 }

    /// `ratio` is the large photo's width over its height, `others` those of the small ones.
    init(size: CGSize, outside: Outside = Outside(), ratio: Double, others ratios: [Double]) {
        let columns = Self.hasColumns(size), compact = Self.isCompact(size)
        let gap: CGFloat = compact ? 10 : 18
        let inset: CGFloat = compact ? 9 : 14
        let barTop = size.height - Self.barHeight

        // The large photo, in its own shape.
        let rowHeight = columns ? 0 : size.height * 0.17
        let lowest = columns ? barTop - 4 : barTop - rowHeight - gap
        let highest = columns ? 12 : size.height * (compact ? 0.08 : 0.165)
        let mostWidth = columns ? size.width * 0.545 : compact ? size.width - 68 : size.width * 0.744
        let mostHeight = max(100, lowest - Self.below - highest)
        let shape = CGFloat(min(2.4, max(0.5, ratio.isFinite && ratio > 0 ? ratio : 1)))
        var photoWidth = mostWidth - 2 * inset
        if photoWidth / shape > mostHeight - 2 * inset { photoWidth = (mostHeight - 2 * inset) * shape }
        let largeSize = CGSize(width: photoWidth + 2 * inset, height: photoWidth / shape + 2 * inset)
        let slack = mostHeight - largeSize.height
        let frame = CGRect(
            // Rows keep the heart in place and let the row above grow; columns center the photo with its caption.
            origin: CGPoint(x: (size.width - largeSize.width) / 2, y: highest + (columns ? slack / 2 : slack)),
            size: largeSize)
        large = Place(frame: frame, inset: inset, radius: compact ? 24 : 30, photoRadius: compact ? 16 : 17)
        heart = CGPoint(x: frame.midX, y: frame.maxY + Self.heartGap + Self.heartSize / 2)
        captionTop = frame.maxY + Self.heartGap + Self.heartSize + Self.captionGap
        captionWidth = max(0, min(size.width - 32, max(frame.width, compact ? 0 : 340)))

        // The lines of small photos around it, and which line each one joins. Neighbors in a line are two different
        // shapes when the favorites alternate, and few favorites spread over both sides.
        let left = -outside.leading, right = size.width + outside.trailing, top = -outside.top
        var lines: [Line]
        let joins: [Int]
        if columns {
            let width = min(196, size.width * 0.166)
            let end = barTop + 4
            func column(_ x: CGFloat, from: CGFloat, to: CGFloat, slots: Int) -> Line {
                Line(isColumn: true, from: top + from, to: to, cross: x, thickness: width, slots: slots)
            }
            lines = [
                column(frame.minX - gap - width, from: -30, to: end, slots: 3),
                column(frame.maxX + gap, from: -54, to: end, slots: 3),
                column(frame.minX - 2 * (gap + width), from: -70, to: end + 8, slots: 4),
                column(frame.maxX + 2 * gap + width, from: -20, to: end + 16, slots: 4),
            ]
            joins = [0, 1, 1, 0, 0, 1, 2, 3, 3, 2, 2, 3, 3, 2]
        } else {
            let width: CGFloat = compact ? 104 : 184
            let over: CGFloat = compact ? 36 : 54
            let above = top - (compact ? 14 : 24)
            lines = [
                Line(
                    isColumn: false, from: left - over, to: right + over, cross: above,
                    thickness: max(40, frame.minY - gap - above), slots: compact ? 2 : 3),
                Line(
                    isColumn: false, from: left - over, to: right + over, cross: lowest + gap,
                    thickness: rowHeight, slots: 4),
                Line(
                    isColumn: true, from: frame.minY, to: lowest, cross: frame.minX - gap - width, thickness: width,
                    slots: compact ? 2 : 3),
                Line(
                    isColumn: true, from: frame.minY, to: lowest, cross: frame.maxX + gap, thickness: width,
                    slots: compact ? 2 : 3),
            ]
            joins = compact ? [0, 0, 1, 1, 1, 1, 2, 3, 3, 2] : [0, 0, 0, 1, 1, 1, 1, 2, 3, 3, 2, 2, 3]
        }
        let count = min(ratios.count, joins.count)
        for index in 0..<count { lines[joins[index]].members.append(index) }
        var frames = [CGRect](repeating: .zero, count: count)
        for line in lines { line.place(ratios, gap: gap, into: &frames) }
        others = frames.map {
            Place(frame: $0, inset: compact ? 4 : 7, radius: compact ? 13 : 18, photoRadius: compact ? 10 : 12)
        }
    }

    /// A column or a row of small photos, which share its length, each close to its own shape.
    private struct Line {
        let isColumn: Bool
        let from: CGFloat
        let to: CGFloat
        /// A column's left edge or a row's top.
        let cross: CGFloat
        /// A column's width or a row's height.
        let thickness: CGFloat
        let slots: Int
        var members: [Int] = []

        func place(_ ratios: [Double], gap: CGFloat, into frames: inout [CGRect]) {
            guard !members.isEmpty else { return }
            let lengths = members.map { index -> CGFloat in
                let ratio = CGFloat(
                    min(1.6, max(0.65, ratios[index].isFinite && ratios[index] > 0 ? ratios[index] : 1)))
                return isColumn ? thickness / ratio : thickness * ratio
            }
            let room = to - from - gap * CGFloat(members.count - 1)
            let natural = lengths.reduce(0, +)
            var scale = room / natural
            // With favorites missing, the ones there are don't stretch over the whole line.
            if members.count < slots { scale = min(1.2, scale) }
            var position = from + max(0, room - natural * scale) / 2
            for (index, length) in zip(members, lengths) {
                let length = length * scale
                frames[index] =
                    isColumn
                    ? CGRect(x: cross, y: position, width: thickness, height: length)
                    : CGRect(x: position, y: cross, width: length, height: thickness)
                position += length + gap
            }
        }
    }
}

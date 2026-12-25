import CoreGraphics

/// Which part of a photo to show when the screen can't show all of it, so faces stay whole.
nonisolated enum DaydreamFraming {
    /// Faces in the background don't count: they are much smaller than the largest one.
    static func foreground(_ faces: [CGRect]) -> [CGRect] {
        let largest = faces.map(\.height).max() ?? 0
        return faces.filter { $0.height >= largest * 0.4 }
    }

    /// How much smaller than filling the screen the photo has to be, so all these faces fit. 1 when they already do.
    static func zoom(for faces: [CGRect], visible: CGSize) -> CGFloat {
        let all = heads(faces).reduce(CGRect.null) { $0.union($1) }
        guard !all.isNull else { return 1 }
        // A little air beside the outer faces, but never smaller than the whole width or height of the screen.
        func fit(_ length: CGFloat, _ room: CGFloat) -> CGFloat { min(1, max(room, room / (length * 1.1))) }
        return min(fit(all.width, visible.width), fit(all.height, visible.height))
    }

    /// Face boxes end at the brow and the ears. Leave room for hair.
    private static func heads(_ faces: [CGRect]) -> [CGRect] {
        faces.map {
            $0.insetBy(dx: -$0.width * 0.12, dy: -$0.height * 0.15).intersection(
                CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        .filter { !$0.isEmpty }
    }

    /// The point to place at the middle of the screen, 40% from its top, in unit coordinates of the photo.
    /// `visible` is the share of the photo's width and height that fits.
    static func focus(on faces: [CGRect], visible: CGSize) -> CGPoint? {
        let heads = heads(faces)
        guard !heads.isEmpty else { return nil }
        let areas = heads.map { $0.width * $0.height }
        let across = heads.map { (min: $0.minX, max: $0.maxX) }, down = heads.map { (min: $0.minY, max: $0.maxY) }
        return CGPoint(
            x: center(across, areas: areas, length: visible.width, anchor: 0.5),
            y: center(down, areas: areas, length: visible.height, anchor: 0.4))
    }

    /// One axis. Holds as many whole faces as fit, always including the largest, and cuts through as few others as possible.
    private static func center(
        _ spans: [(min: CGFloat, max: CGFloat)], areas: [CGFloat], length: CGFloat, anchor: CGFloat
    ) -> CGFloat {
        let slack: CGFloat = 0.0001
        let low = spans.map(\.min).min()!, high = spans.map(\.max).max()!
        guard high - low > length + slack else { return (low + high) / 2 }
        let main = spans[areas.indices.max { areas[$0] < areas[$1] }!]
        guard main.max - main.min <= length else { return (main.min + main.max) / 2 }

        // The best window starts at one of the faces or ends at one.
        let starts = (spans.map(\.min) + spans.map { $0.max - length })
            .filter { $0 <= main.min + slack && $0 + length >= main.max - slack }
        var group = [main]
        var best: (count: Int, area: CGFloat) = (0, 0)
        for start in starts {
            let held = spans.indices.filter {
                spans[$0].min >= start - slack && spans[$0].max <= start + length + slack
            }
            let area = held.reduce(0) { $0 + areas[$1] }
            if (held.count, area) > best {
                best = (held.count, area)
                group = held.map { spans[$0] }
            }
        }

        // Center the group, unless moving a little avoids cutting through someone beside it.
        let from = group.map(\.min).min()!, to = group.map(\.max).max()!
        let range = max(0, to - length)...max(max(0, to - length), min(1 - length, from))
        let ideal = min(range.upperBound, max(range.lowerBound, (from + to) / 2 - length * anchor))
        let choices = [ideal] + (spans.map(\.max) + spans.map { $0.min - length }).filter { range.contains($0) }
        func cuts(_ start: CGFloat) -> Int {
            spans.count { span in
                [start, start + length].contains { $0 > span.min + slack && $0 < span.max - slack }
            }
        }
        let start = choices.map { (start: $0, cuts: cuts($0)) }.min {
            ($0.cuts, abs($0.start - ideal)) < ($1.cuts, abs($1.start - ideal))
        }!.start
        return start + length * anchor
    }
}

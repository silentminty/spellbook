import CoreGraphics

/// Where the bubbles go: round, none over another, all inside, and the same for the same sizes and space.
///
/// They are laid in rows. Each one drops from the top until it rests on those above it, so the rows fit into each other.
nonisolated enum SearchBubbleLayout {
    struct Spot: Equatable, Sendable {
        let center: CGPoint
        let diameter: CGFloat
    }

    /// Between two bubbles and at the edges. Each drifts `drift` points either way, so they never meet.
    static let gap: CGFloat = 8
    static let drift: CGFloat = 3
    static let smallest: CGFloat = 80

    /// Grow in the same five-percent steps as shrinking, trying the largest arrangement first.
    private static let growingScales = (17...34).reversed().map { CGFloat($0) / 20 }

    /// The share of a row's spare width before each bubble and after the last.
    private static let spread: [CGFloat] = [0.5, 1, 0.8, 0.6, 0.7]
    /// How far a bubble hangs below where it would rest, so a row isn't a straight line.
    private static let lift: [CGFloat] = [10, 0, 14, 4]

    /// Spots for the first bubbles that fit. The likeliest come first, so those left out are the least likely.
    /// `textScale` makes them larger, for large text.
    static func place(_ sizes: [CGFloat], width: CGFloat, height: CGFloat, textScale: CGFloat = 1, grow: Bool = false)
        -> [Spot]
    {
        let placed = place(sizes, keeping: [], width: width, height: height, textScale: textScale, grow: grow)
        return placed.sorted { $0.key < $1.key }.map(\.value)
    }

    /// The same, but those at `keeping` get a spot also when less likely than others that are left out. The answer says
    /// which bubble has which spot.
    static func place(
        _ sizes: [CGFloat], keeping: Set<Int>, width: CGFloat, height: CGFloat, textScale: CGFloat = 1,
        grow: Bool = false
    ) -> [Int: Spot] {
        guard width > 2 * gap else { return [:] }
        let kept = sizes.indices.filter(keeping.contains)
        let others = sizes.indices.filter { !keeping.contains($0) }
        let scales: [CGFloat] = grow ? growingScales : [1, 0.95, 0.9, 0.85]
        for count in stride(from: sizes.count, through: 1, by: -1) {
            let chosen = (kept.prefix(count) + others.prefix(max(0, count - kept.count))).sorted()
            for scale in scales {
                let diameters = chosen.map { index in
                    let size = max(sizes[index] * scale, smallest) * textScale
                    let capped = grow ? min(size, sizes[index] * 1.7, 230) : size
                    return min(capped, width - 2 * gap)
                }
                if let spots = fit(diameters, width: width, height: height, grow: grow) {
                    return Dictionary(uniqueKeysWithValues: zip(chosen, spots))
                }
            }
        }
        return [:]
    }

    private static func fit(_ diameters: [CGFloat], width: CGFloat, height: CGFloat, grow: Bool) -> [Spot]? {
        let perRow = grow ? diameters.count : max(3, Int(width / 130))
        var spots: [Spot] = []
        var next = 0
        var row = 0
        while next < diameters.count {
            // The first row has the biggest, one fewer.
            let capacity = row == 0 && !grow ? perRow - 1 : perRow
            var members = [diameters[next]]
            var used = diameters[next] + 2 * gap
            next += 1
            while next < diameters.count, members.count < capacity, used + gap + diameters[next] <= width {
                used += gap + diameters[next]
                members.append(diameters[next])
                next += 1
            }
            // Give a lone last bubble a neighbor if the pair fits.
            if grow, next == diameters.count - 1, members.count > 2,
                diameters[next - 1] + diameters[next] + 3 * gap <= width
            {
                next -= 1
                used -= members.removeLast() + gap
            }
            let weights = (0...members.count).map { spread[(row * 3 + $0) % spread.count] }
            let spare = max(0, width - used) / weights.reduce(0, +)
            var x = gap
            for (slot, diameter) in members.enumerated() {
                x += spare * weights[slot]
                let center = x + diameter / 2
                let rest = resting(diameter, x: center, on: spots)
                spots.append(
                    Spot(
                        center: CGPoint(x: center, y: rest + lift[(row * 2 + slot) % lift.count]), diameter: diameter))
                x += diameter + gap
            }
            row += 1
        }
        let bottom = spots.map { $0.center.y + $0.diameter / 2 }.max() ?? 0
        guard bottom + gap <= height else { return nil }
        return spaced(spots, height: height)
    }

    /// The highest center a bubble at `x` can have without touching one that is there.
    private static func resting(_ diameter: CGFloat, x: CGFloat, on spots: [Spot]) -> CGFloat {
        spots.reduce(gap + diameter / 2) { lowest, spot in
            let apart = (diameter + spot.diameter) / 2 + gap
            let across = x - spot.center.x
            guard abs(across) < apart else { return lowest }
            return max(lowest, spot.center.y + (apart * apart - across * across).squareRoot())
        }
    }

    /// Uses up spare height: the rows move apart a little, and the whole group moves to the middle.
    private static func spaced(_ spots: [Spot], height: CGFloat) -> [Spot] {
        // Stretching from the top only moves centers apart, so nothing comes to overlap.
        let stretch = spots.map { (height - gap - $0.diameter / 2) / $0.center.y }.min() ?? 1
        let factor = min(max(stretch, 1), 1.3)
        let bottom = spots.map { $0.center.y * factor + $0.diameter / 2 }.max() ?? 0
        let shift = max(0, height - gap - bottom) / 2
        return spots.map {
            Spot(center: CGPoint(x: $0.center.x, y: $0.center.y * factor + shift), diameter: $0.diameter)
        }
    }
}

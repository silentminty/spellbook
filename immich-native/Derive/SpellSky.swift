import Foundation
import CoreGraphics

/// How Home shows the spells: a bento of tiles, a sky of stars, a book or a reading of cards.
nonisolated enum SpellLayoutStyle: String, CaseIterable, Sendable {
    case bento
    case sky
    case book
    case reading

    /// The layouts that have a view today; the Arrange switch lists only these.
    static let available: [SpellLayoutStyle] = [.bento, .sky, .book, .reading]
}

/// Pure rules for the "sky" layout of the Home spells: where each spell's star sits, how bright
/// it is, how tall the sky is and which stars a dashed constellation line joins.
///
/// Stars are scattered like a constellation, not set in rows: each one, in saved order, tries a
/// few horizontal spots (picked from its `SpellID`, so the picture is the same on every launch)
/// and takes the one where it can sit highest without touching a star already placed. Boxes (the
/// star plus its label) never overlap or leave the sky, and the sky stays compact.
nonisolated enum SpellSky {
    enum Magnitude: Hashable, Sendable {
        /// Today's spell: the biggest star, with a halo and a subtitle.
        case hero
        /// The next `brightCount` spells in saved order.
        case bright
        case dim
    }

    struct Star: Hashable, Sendable {
        let id: SpellID
        let magnitude: Magnitude
        /// Where the star itself is drawn, in points from the sky's top leading corner.
        let center: CGPoint
        /// The star plus its label (and the hero's subtitle): the area it owns and its touch target.
        let box: CGRect
    }

    /// A dashed line between two stars.
    struct Line: Hashable, Sendable {
        let from: SpellID
        let to: SpellID
    }

    struct Layout: Hashable, Sendable {
        let stars: [Star]
        let lines: [Line]
        let height: CGFloat

        static let empty = Layout(stars: [], lines: [], height: 0)
    }

    /// How many spells after the hero are bright.
    static let brightCount = 4

    // MARK: Measurements (points)

    static let sideMargin: CGFloat = 16
    static let topMargin: CGFloat = 24
    /// Room under the last star for the hint line.
    static let bottomMargin: CGFloat = 64
    /// Clear space kept around every box.
    static let gap: CGFloat = 6
    /// Each star sits at least this far below the top of the one before it, so the sky reads
    /// top to bottom in saved order.
    static let minStep: CGFloat = 22
    /// Lines longer than this are left out: constellations join near neighbors only.
    static let maxLineLength: CGFloat = 190

    /// Height of the band the star itself is drawn in, per magnitude.
    static func glyphBand(_ m: Magnitude) -> CGFloat {
        switch m { case .hero: 64; case .bright: 30; case .dim: 24 }
    }

    /// Box for a star: wide enough for its name on one line (estimated from its length at the
    /// label sizes the view uses), never narrower than a 44 pt touch target.
    static func boxSize(_ id: SpellID, _ m: Magnitude, maxWidth: CGFloat) -> CGSize {
        let chars = CGFloat(id.title.count)
        switch m {
        case .hero:
            return CGSize(width: min(maxWidth, max(150, chars * 9.4 + 12)), height: glyphBand(.hero) + 4 + 20 + 18)
        case .bright:
            return CGSize(width: min(maxWidth, max(56, chars * 7.6 + 12)), height: glyphBand(.bright) + 2 + 18)
        case .dim:
            return CGSize(width: min(maxWidth, max(56, chars * 7.4 + 12)), height: glyphBand(.dim) + 2 + 18)
        }
    }

    // MARK: Layout

    /// The sky for `visible` (in saved order) at `width` points. `hero` is moved to the front,
    /// so it is the first star at the top; it is ignored when it isn't in `visible`.
    static func layout(visible: [SpellID], hero: SpellID?, width: CGFloat) -> Layout {
        var seen = Set<SpellID>()
        var sequence = visible.filter { seen.insert($0).inserted }
        guard !sequence.isEmpty, width > 0 else { return .empty }
        var heroID: SpellID?
        if let hero, let i = sequence.firstIndex(of: hero) {
            sequence.remove(at: i)
            sequence.insert(hero, at: 0)
            heroID = hero
        }

        let usable = max(1, width - 2 * sideMargin)
        var stars: [Star] = []
        var previousTop: CGFloat = topMargin - minStep
        var lastX: CGFloat?
        for (i, id) in sequence.enumerated() {
            let magnitude: Magnitude = id == heroID ? .hero : (i - (heroID == nil ? 0 : 1) < brightCount ? .bright : .dim)
            let size = boxSize(id, magnitude, maxWidth: usable)
            let floor = previousTop + minStep
            var best: CGRect?
            for x in candidateXs(for: id, boxWidth: size.width, usable: usable, avoiding: lastX) {
                let y = lowestFreeY(x: x, size: size, from: floor, placed: stars.map(\.box))
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                if best == nil || rect.minY < best!.minY - 0.5 { best = rect }
            }
            let box = best!
            stars.append(Star(id: id, magnitude: magnitude,
                              center: CGPoint(x: box.midX, y: box.minY + glyphBand(magnitude) / 2), box: box))
            previousTop = box.minY
            lastX = box.midX
        }
        let bottom = stars.map(\.box.maxY).max() ?? 0
        return Layout(stars: stars, lines: lines(for: stars), height: bottom + bottomMargin)
    }

    /// The first y at or below `from` where a box of `size` at `x` touches no placed box.
    private static func lowestFreeY(x: CGFloat, size: CGSize, from: CGFloat, placed: [CGRect]) -> CGFloat {
        var y = from
        while true {
            let rect = CGRect(x: x, y: y, width: size.width, height: size.height).insetBy(dx: -gap, dy: -gap)
            guard let hit = placed.filter({ $0.intersects(rect) }).max(by: { $0.maxY < $1.maxY }) else { return y }
            y = hit.maxY + 2 * gap
        }
    }

    /// Up to five leading x positions to try, in an order seeded from the spell's id, skipping
    /// spots right under the previous star so the sky zigzags.
    private static func candidateXs(for id: SpellID, boxWidth: CGFloat, usable: CGFloat, avoiding lastX: CGFloat?) -> [CGFloat] {
        let room = max(0, usable - boxWidth)
        var rng = SeededGenerator(seed: seed(for: id))
        var fractions = [0.0, 0.25, 0.5, 0.75, 1.0].map { min(1, max(0, $0 + Double.random(in: -0.08...0.08, using: &rng))) }
        fractions.shuffle(using: &rng)
        let xs = fractions.map { sideMargin + room * CGFloat($0) }
        guard let lastX else { return xs }
        let apart = xs.filter { abs(($0 + boxWidth / 2) - lastX) > boxWidth * 0.6 }
        return apart.isEmpty ? xs : apart
    }

    /// Joins each star to the next in saved order, in small groups of up to four, leaving out lines
    /// longer than `maxLineLength` and lines that would cross any star's label. A lone star has no line.
    static func lines(for stars: [Star]) -> [Line] {
        let byID = Dictionary(uniqueKeysWithValues: stars.map { ($0.id, $0.center) })
        // A star's label area: its box below the glyph band.
        let labels = stars.map { s in
            CGRect(x: s.box.minX, y: s.box.minY + glyphBand(s.magnitude), width: s.box.width,
                   height: s.box.height - glyphBand(s.magnitude)).insetBy(dx: 4, dy: 0)
        }
        return lines(for: stars.map(\.id)).filter { line in
            guard let a = byID[line.from], let b = byID[line.to] else { return false }
            guard hypot(a.x - b.x, a.y - b.y) <= maxLineLength else { return false }
            return !labels.contains { segment(a, b, crosses: $0) }
        }
    }

    /// Whether the segment from `a` to `b` passes through `rect` (sampled every 4 pt).
    private static func segment(_ a: CGPoint, _ b: CGPoint, crosses rect: CGRect) -> Bool {
        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 4))
        return (0...steps).contains { i in
            let t = CGFloat(i) / CGFloat(steps)
            return rect.contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
    }

    /// Splits the sequence into the fewest groups of at most four, as even as possible, and joins
    /// each star to the next within its group.
    static func lines(for sequence: [SpellID]) -> [Line] {
        let n = sequence.count
        guard n >= 2 else { return [] }
        let groups = (n + 3) / 4
        var result: [Line] = []
        var start = 0
        for g in 0..<groups {
            let size = n / groups + (g < n % groups ? 1 : 0)
            let members = sequence[start..<start + size]
            result += zip(members, members.dropFirst()).map { Line(from: $0, to: $1) }
            start += size
        }
        return result
    }

    /// A stable seed for a spell, from its raw value (FNV-1a), so it sits in the same place on every launch.
    private static func seed(for id: SpellID) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in id.rawValue.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        return hash
    }
}

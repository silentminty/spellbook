import Foundation
import CoreGraphics

/// How Home shows the spells: a bento of tiles or a sky of stars.
nonisolated enum SpellLayoutStyle: String, CaseIterable, Sendable {
    case bento
    case sky
}

/// Pure rules for the "sky" layout of the Home spells: where each spell's star sits, how bright
/// it is, how tall the sky is and which stars a dashed constellation line joins.
///
/// Stars are laid in rows. Every row is cut into equal cells and each star lives inside its own
/// cell, nudged by an offset seeded from its `SpellID`, so boxes (the star plus its label) can
/// never overlap or leave the sky, and the picture is the same on every launch and every day.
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

    static let sideMargin: CGFloat = 12
    static let topMargin: CGFloat = 20
    static let bottomMargin: CGFloat = 28
    /// Extra room in every row that a star's vertical offset can use.
    static let rowSlack: CGFloat = 22
    /// Narrowest cell a row is cut into; sets how many stars fit in a row.
    static let minCellWidth: CGFloat = 108

    /// Height of the band the star itself is drawn in, and of the whole box, per magnitude.
    static func glyphBand(_ m: Magnitude) -> CGFloat {
        switch m { case .hero: 60; case .bright: 32; case .dim: 24 }
    }
    static func boxSize(_ m: Magnitude, cellWidth: CGFloat) -> CGSize {
        switch m {
        case .hero: CGSize(width: min(150, cellWidth), height: 60 + 36 + 18)
        case .bright: CGSize(width: min(104, cellWidth), height: 32 + 36)
        case .dim: CGSize(width: min(104, cellWidth), height: 24 + 36)
        }
    }

    // MARK: Layout

    /// The sky for `visible` (in saved order) at `width` points. `hero` is moved to the front,
    /// so it lands in the first row; it is ignored when it isn't in `visible`.
    /// Lines join neighbors in that sequence, in small groups of up to four stars.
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
        let perRow = max(2, Int(usable / minCellWidth))

        var stars: [Star] = []
        var y = topMargin
        var next = 0
        var row = 0
        while next < sequence.count {
            // Rows alternate in length so the sky doesn't look like a grid.
            let capacity = row % 2 == 0 ? max(1, perRow - 1) : perRow
            let members = Array(sequence[next..<min(sequence.count, next + capacity)])
            let cellWidth = usable / CGFloat(members.count)
            let mags = members.enumerated().map { i, id -> Magnitude in
                if id == heroID { return .hero }
                return next + i - (heroID == nil ? 0 : 1) < brightCount ? .bright : .dim
            }
            let sizes = mags.map { boxSize($0, cellWidth: cellWidth) }
            let rowHeight = (sizes.map(\.height).max() ?? 0) + rowSlack
            for (i, id) in members.enumerated() {
                let size = sizes[i]
                let jitter = unitOffsets(for: id)
                let x = sideMargin + CGFloat(i) * cellWidth + (cellWidth - size.width) * jitter.x
                let top = y + (rowHeight - size.height) * jitter.y
                let box = CGRect(x: x, y: top, width: size.width, height: size.height)
                stars.append(Star(
                    id: id, magnitude: mags[i],
                    center: CGPoint(x: box.midX, y: box.minY + glyphBand(mags[i]) / 2), box: box
                ))
            }
            y += rowHeight
            next += members.count
            row += 1
        }
        return Layout(stars: stars, lines: lines(for: sequence), height: y + bottomMargin)
    }

    /// Splits the sequence into the fewest groups of at most four, as even as possible, and joins
    /// each star to the next within its group. A lone star has no line.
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

    // MARK: Jitter

    /// Two stable numbers in 0...1 for a spell, derived from its raw value (FNV-1a), so the
    /// same spell sits in the same place on every launch.
    private static func unitOffsets(for id: SpellID) -> (x: CGFloat, y: CGFloat) {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in id.rawValue.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        var rng = SeededGenerator(seed: hash)
        return (CGFloat(Double.random(in: 0...1, using: &rng)), CGFloat(Double.random(in: 0...1, using: &rng)))
    }
}

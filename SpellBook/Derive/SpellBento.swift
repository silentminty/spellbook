import Foundation
import CoreGraphics

/// How big a spell's tile is on Home's bento deck. Saved and synced as its raw value.
nonisolated enum SpellTileSize: String, CaseIterable, Hashable, Sendable {
    /// Full width, tall.
    case large
    /// Full width, short. A row of its own.
    case wide
    /// Half width. Sits beside another small tile.
    case small

    /// Tile height in points.
    var height: CGFloat {
        switch self {
        case .large: 204
        case .wide: 104
        case .small: 160
        }
    }
}

/// One row of the bento deck.
///
/// Two columns (iPhone): `large`, `wide` and `pair` span the full width.
/// Four columns (iPad): `hero` and `join` are added, and `large`, `wide` and `pair` appear
/// inside them as half-width units (two columns each).
nonisolated indirect enum SpellBentoRow: Hashable, Sendable {
    case large(SpellID)
    case wide(SpellID)
    case pair(SpellID, SpellID)
    /// Four columns only: a large tile takes the leading 2 columns × 2 rows. `beside` is what fills
    /// the 2 × 2 space next to it: up to two units, each a `wide` or a `pair`, stacked.
    /// With no `beside` it is a full-width large tile.
    case hero(SpellID, beside: [SpellBentoRow])
    /// Four columns only: two half-width units side by side.
    case join(SpellBentoRow, SpellBentoRow)

    /// The spells in this row, in reading order.
    var spells: [SpellID] {
        switch self {
        case .large(let a), .wide(let a): [a]
        case .pair(let a, let b): [a, b]
        case .hero(let h, let beside): [h] + beside.flatMap(\.spells)
        case .join(let a, let b): a.spells + b.spells
        }
    }
}

nonisolated extension SpellID {
    /// The size a spell has until the user gives it another.
    var usualSize: SpellTileSize {
        switch self {
        case .yearsAgoToday: .large
        case .wideWorld, .impossibleDay: .wide
        case .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport, .goldenHour,
            .whereItBegan:
            .small
        }
    }

    /// A wide Bento tile's own height, when it isn't the usual one. Live portraits is as tall as the large
    /// tile, so the photo behind its plate is big enough to see.
    var wideTileHeight: CGFloat? { self == .livePortraits ? SpellTileSize.large.height : nil }
}

nonisolated enum SpellBento {
    /// Space between tiles, across and down.
    static let gap: CGFloat = 12

    /// Whole days from a fixed reference date to `today`'s wall-clock date.
    /// Changes once a day and is stable within a day.
    static func dayNumber(today: Date) -> Int {
        let reference = LocalClock.date(year: 2020, month: 1, day: 1)
        let day = LocalClock.startOfDay(today)
        return LocalClock.calendar.dateComponents([.day], from: reference, to: day).day ?? 0
    }

    // MARK: Packing

    /// Packs the visible spells into rows, in order, each at its size in `sizes` (its usual size without one).
    /// A large or wide spell is a row of its own. A small spell pairs with the next small spell later
    /// in the order. A small with no partner left is drawn wide. Nothing is dropped or repeated.
    ///
    /// With `columns` of 4 or more (iPad) the same units are laid on a 4-column grid: a large tile
    /// takes 2 × 2 and the next two units (up to the next large one) fill the space beside it; two large
    /// tiles in a row stand side by side. The other units go two to a row, preferring a partner of the same
    /// kind so row heights match, without reaching past a large tile. A lone wide unit then spans the row,
    /// and a lone pair becomes two wides. Fewer columns give the iPhone layout.
    static func pack(visible: [SpellID], sizes: [SpellID: SpellTileSize] = [:], columns: Int = 2) -> [SpellBentoRow] {
        let rows = packTwoColumns(visible: visible, sizes: sizes)
        guard columns >= 4 else { return rows }
        return fourColumns(rows)
    }

    private static func packTwoColumns(visible: [SpellID], sizes: [SpellID: SpellTileSize]) -> [SpellBentoRow] {
        var seen = Set<SpellID>()
        let spells = visible.filter { seen.insert($0).inserted }
        func size(_ id: SpellID) -> SpellTileSize { sizes[id] ?? id.usualSize }

        var rows: [SpellBentoRow] = []
        var used = Set<Int>()
        for (i, id) in spells.enumerated() where !used.contains(i) {
            used.insert(i)
            switch size(id) {
            case .large: rows.append(.large(id))
            case .wide: rows.append(.wide(id))
            case .small:
                if let j = spells.indices.first(where: { $0 > i && !used.contains($0) && size(spells[$0]) == .small }) {
                    used.insert(j)
                    rows.append(.pair(id, spells[j]))
                } else {
                    rows.append(.wide(id))
                }
            }
        }
        return rows
    }

    /// Re-flows the two-column rows onto four columns.
    private static func fourColumns(_ rows: [SpellBentoRow]) -> [SpellBentoRow] {
        func isLarge(_ r: SpellBentoRow) -> Bool { if case .large = r { true } else { false } }
        func isPair(_ r: SpellBentoRow) -> Bool { if case .pair = r { true } else { false } }

        var units = rows
        var out: [SpellBentoRow] = []
        while !units.isEmpty {
            let first = units.removeFirst()
            if case .large(let large) = first {
                let beside = Array(units.prefix { !isLarge($0) }.prefix(2))
                units.removeFirst(beside.count)
                if beside.isEmpty, let next = units.first {
                    units.removeFirst()
                    out.append(.join(first, next))
                } else {
                    out.append(.hero(large, beside: beside))
                }
                continue
            }
            let reach = units.prefix { !isLarge($0) }
            if let like = reach.firstIndex(where: { isPair($0) == isPair(first) }) ?? reach.indices.first {
                out.append(.join(first, units.remove(at: like)))
            } else if case .pair(let a, let b) = first {
                out.append(.join(.wide(a), .wide(b)))
            } else {
                out.append(first)
            }
        }
        return out
    }

    // MARK: Where tiles are

    /// A row's height when nothing beside it asks for more.
    static func naturalHeight(_ row: SpellBentoRow) -> CGFloat {
        switch row {
        case .large: SpellTileSize.large.height
        case .wide(let a): a.wideTileHeight ?? SpellTileSize.wide.height
        case .pair: SpellTileSize.small.height
        case .join(let a, let b): max(naturalHeight(a), naturalHeight(b))
        case .hero(_, let beside):
            beside.isEmpty
                ? SpellTileSize.large.height
                : max(
                    SpellTileSize.large.height, beside.map(naturalHeight).reduce(0, +) + gap * CGFloat(beside.count - 1)
                )
        }
    }

    /// The height each unit beside a large tile gets. Spare height (a lone unit beside it) goes to the
    /// units so no gap is left.
    static func besideHeights(_ beside: [SpellBentoRow], in total: CGFloat) -> [CGFloat] {
        guard !beside.isEmpty else { return [] }
        let natural = beside.map(naturalHeight)
        let spare = (total - natural.reduce(0, +) - gap * CGFloat(beside.count - 1)) / CGFloat(beside.count)
        return natural.map { $0 + spare }
    }

    /// Where each tile of `rows` is in a deck `width` points wide, from the deck's top left corner.
    static func frames(_ rows: [SpellBentoRow], width: CGFloat) -> [SpellID: CGRect] {
        var frames: [SpellID: CGRect] = [:]

        func halves(_ rect: CGRect) -> (CGRect, CGRect) {
            let w = (rect.width - gap) / 2
            return (
                CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height),
                CGRect(x: rect.minX + w + gap, y: rect.minY, width: w, height: rect.height)
            )
        }
        func place(_ row: SpellBentoRow, in rect: CGRect) {
            switch row {
            case .large(let a), .wide(let a): frames[a] = rect
            case .pair(let a, let b):
                (frames[a], frames[b]) = halves(rect)
            case .join(let a, let b):
                let (left, right) = halves(rect)
                place(a, in: left)
                place(b, in: right)
            case .hero(let large, let beside):
                guard !beside.isEmpty else { frames[large] = rect; return }
                let (left, right) = halves(rect)
                frames[large] = left
                var y = right.minY
                for (unit, height) in zip(beside, besideHeights(beside, in: rect.height)) {
                    place(unit, in: CGRect(x: right.minX, y: y, width: right.width, height: height))
                    y += height + gap
                }
            }
        }

        var y: CGFloat = 0
        for row in rows {
            let height = naturalHeight(row)
            place(row, in: CGRect(x: 0, y: y, width: width, height: height))
            y += height + gap
        }
        return frames
    }

    /// The size each tile of `rows` is drawn at. A small spell without a partner is drawn wide.
    static func drawnSizes(_ rows: [SpellBentoRow]) -> [SpellID: SpellTileSize] {
        var sizes: [SpellID: SpellTileSize] = [:]
        func add(_ row: SpellBentoRow) {
            switch row {
            case .large(let a): sizes[a] = .large
            case .wide(let a): sizes[a] = .wide
            case .pair(let a, let b): (sizes[a], sizes[b]) = (.small, .small)
            case .hero(let large, let beside):
                sizes[large] = .large
                beside.forEach(add)
            case .join(let a, let b):
                add(a)
                add(b)
            }
        }
        rows.forEach(add)
        return sizes
    }

    // MARK: Resizing

    /// How far the resize handle is dragged for each step.
    static let resizeStep: CGFloat = 60

    /// The size under a resize handle dragged `translation` from where it was taken, on a tile of `size`.
    /// Right and down make it bigger, left and up smaller: small, wide, large.
    static func resized(_ size: SpellTileSize, by translation: CGSize) -> SpellTileSize {
        let steps: [SpellTileSize] = [.small, .wide, .large]
        let from = steps.firstIndex(of: size) ?? 0
        let moved = Int(((translation.width + translation.height) / resizeStep).rounded())
        return steps[min(max(from + moved, 0), steps.count - 1)]
    }

    // MARK: Dragging

    /// The saved order while `spell` is dragged and the finger is at `point`, in the deck's coordinates.
    /// Showing this order while dragging, and keeping it on letting go, gives the same Home both times.
    ///
    /// `spell` stays put while the finger is on it. Otherwise it goes where packing puts it under the finger,
    /// as few places away as possible; above the deck it goes first and below it last. Where no place would
    /// bring it under the finger (a gap, or part of a taller tile), nothing moves yet. Asking again at the same
    /// point therefore gives the same answer, so tiles never jump back and forth under a resting finger.
    ///
    /// `order` is the whole saved order and `shown` the spells on Home; the others keep their places.
    static func dragging(
        _ spell: SpellID, to point: CGPoint, order: [SpellID], shown: Set<SpellID>,
        sizes: [SpellID: SpellTileSize], columns: Int, width: CGFloat
    ) -> [SpellID] {
        let visible = order.filter(shown.contains)
        guard let current = visible.firstIndex(of: spell) else { return order }
        let others = visible.filter { $0 != spell }

        func frames(at index: Int) -> [SpellID: CGRect] {
            var candidate = others
            candidate.insert(spell, at: index)
            return self.frames(pack(visible: candidate, sizes: sizes, columns: columns), width: width)
        }

        let now = frames(at: current)
        if now[spell]?.contains(point) == true { return order }

        let target: Int
        let under = (0...others.count)
            .sorted { (abs($0 - current), $0) < (abs($1 - current), $1) }
            .first { frames(at: $0)[spell]?.contains(point) == true }
        if let under {
            target = under
        } else if point.y < 0 {
            target = 0
        } else if point.y > now.values.map(\.maxY).max() ?? 0 {
            target = others.count
        } else {
            return order
        }
        guard target != current else { return order }

        var result = order.filter { $0 != spell }
        if target < others.count, let i = result.firstIndex(of: others[target]) {
            result.insert(spell, at: i)
        } else if let last = others.last, let i = result.firstIndex(of: last) {
            result.insert(spell, at: i + 1)
        }
        return result
    }
}

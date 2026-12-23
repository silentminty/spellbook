import Foundation

/// How big a spell's tile is on Home's bento deck.
nonisolated enum SpellTileSize: Hashable, Sendable {
    /// Full width, tall. Only today's spell.
    case large
    /// Full width, short. A row of its own.
    case wide
    /// Half width. Sits beside another small tile.
    case small
}

/// One row of the bento deck.
///
/// Two columns (iPhone): `large`, `wide` and `pair` span the full width.
/// Four columns (iPad): `hero` and `join` are added, and `wide` and `pair` may also appear
/// inside them as half-width units (two columns each).
nonisolated indirect enum SpellBentoRow: Hashable, Sendable {
    case large(SpellID)
    case wide(SpellID)
    case pair(SpellID, SpellID)
    /// Four columns only: the hero takes the leading 2 columns × 2 rows. `beside` is what fills
    /// the 2 × 2 space next to it: up to two units, each a `wide` or a `pair`, stacked.
    /// With no `beside` the hero is a full-width large tile.
    case hero(SpellID, beside: [SpellBentoRow])
    /// Four columns only: two half-width units (`wide` or `pair`) side by side.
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
    /// The size a spell takes when it isn't today's spell.
    var usualSize: SpellTileSize {
        switch self {
        case .yearsAgoToday, .wideWorld, .impossibleDay: .wide
        case .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport, .goldenHour,
             .whereItBegan: .small
        }
    }
}

nonisolated enum SpellBento {
    /// Whole days from a fixed reference date to `today`'s wall-clock date.
    /// Changes once a day and is stable within a day.
    static func dayNumber(today: Date) -> Int {
        let reference = LocalClock.date(year: 2020, month: 1, day: 1)
        let day = LocalClock.startOfDay(today)
        return LocalClock.calendar.dateComponents([.day], from: reference, to: day).day ?? 0
    }

    /// Today's spell, picked from the visible spells (available and not hidden).
    /// Years ago today wins when visible; otherwise the pick rotates daily through the list.
    /// `today` is a wall-clock date as used by `LocalClock`.
    static func todaysSpell(visible: [SpellID], today: Date) -> SpellID? {
        guard !visible.isEmpty else { return nil }
        if visible.contains(.yearsAgoToday) { return .yearsAgoToday }
        let n = dayNumber(today: today)
        let index = ((n % visible.count) + visible.count) % visible.count
        return visible[index]
    }

    /// Packs the visible spells into rows: the hero first as large, then the rest in order.
    /// A wide spell is a row of its own. A small spell pairs with the next small spell later
    /// in the order. A small with no partner left becomes wide. Nothing is dropped or repeated.
    ///
    /// With `columns` of 4 or more (iPad) the same units are laid on a 4-column grid: the hero
    /// takes 2 × 2 and the next two units fill the space beside it; after that, units pair up
    /// two to a row, preferring a partner of the same kind so row heights match. A lone wide
    /// unit then spans the row, and a lone pair becomes two wides. Fewer columns give the
    /// iPhone layout.
    static func pack(visible: [SpellID], hero: SpellID?, columns: Int = 2) -> [SpellBentoRow] {
        let rows = packTwoColumns(visible: visible, hero: hero)
        guard columns >= 4 else { return rows }
        return fourColumns(rows)
    }

    /// Re-flows the two-column rows (hero first, if any) onto four columns.
    private static func fourColumns(_ rows: [SpellBentoRow]) -> [SpellBentoRow] {
        var units = rows
        var out: [SpellBentoRow] = []
        if case .large(let h)? = units.first {
            units.removeFirst()
            let beside = Array(units.prefix(2))
            units.removeFirst(beside.count)
            out.append(.hero(h, beside: beside))
        }
        func isPair(_ r: SpellBentoRow) -> Bool { if case .pair = r { true } else { false } }
        while !units.isEmpty {
            let first = units.removeFirst()
            guard !units.isEmpty else {
                if case .pair(let a, let b) = first { out.append(.join(.wide(a), .wide(b))) } else { out.append(first) }
                break
            }
            let like = units.firstIndex { isPair($0) == isPair(first) } ?? 0
            out.append(.join(first, units.remove(at: like)))
        }
        return out
    }

    private static func packTwoColumns(visible: [SpellID], hero: SpellID?) -> [SpellBentoRow] {
        var rows: [SpellBentoRow] = []
        var seen = Set<SpellID>()
        var rest: [SpellID] = []
        if let hero, visible.contains(hero) {
            rows.append(.large(hero))
            seen.insert(hero)
        }
        for id in visible where seen.insert(id).inserted { rest.append(id) }

        var used = Set<Int>()
        for (i, id) in rest.enumerated() where !used.contains(i) {
            used.insert(i)
            switch id.usualSize {
            case .small:
                if let j = rest.indices.first(where: { $0 > i && !used.contains($0) && rest[$0].usualSize == .small }) {
                    used.insert(j)
                    rows.append(.pair(id, rest[j]))
                } else {
                    rows.append(.wide(id))
                }
            case .wide, .large:
                rows.append(.wide(id))
            }
        }
        return rows
    }
}

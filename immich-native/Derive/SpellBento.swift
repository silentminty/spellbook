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
nonisolated enum SpellBentoRow: Hashable, Sendable {
    case large(SpellID)
    case wide(SpellID)
    case pair(SpellID, SpellID)

    var spells: [SpellID] {
        switch self {
        case .large(let a), .wide(let a): [a]
        case .pair(let a, let b): [a, b]
        }
    }
}

nonisolated extension SpellID {
    /// The size a spell takes when it isn't today's spell.
    var usualSize: SpellTileSize {
        switch self {
        case .colorOfYear, .livePortraits, .lastTrip, .yearsAgoToday: .wide
        case .peopleOverTime, .spin, .play: .small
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
    static func pack(visible: [SpellID], hero: SpellID?) -> [SpellBentoRow] {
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

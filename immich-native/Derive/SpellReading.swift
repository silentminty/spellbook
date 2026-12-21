import Foundation

/// Pure rules for the "Reading" layout: three spells drawn for today and the rest left in the deck.
nonisolated enum SpellReading {
    /// How many cards are drawn face up.
    static let drawnCount = 3

    struct Draw: Hashable, Sendable {
        /// The drawn cards, left to right. With three cards the hero (when present) is in the middle.
        let cards: [SpellID]
        /// Every other visible spell, in saved order.
        let rest: [SpellID]
    }

    /// Draws up to three cards. The hero is always drawn; two more come from the other visible spells,
    /// picked by a rotation that moves one step per day (so the draw is stable within a day and
    /// changes the next). With no hero, the cards are three spells from the same rotation.
    /// `today` is a wall-clock date as used by `LocalClock`.
    static func draw(visible: [SpellID], hero: SpellID?, today: Date) -> Draw {
        let hero = hero.flatMap { visible.contains($0) ? $0 : nil }
        let others = visible.filter { $0 != hero }
        let day = SpellBento.dayNumber(today: today)
        let wanted = hero == nil ? drawnCount : drawnCount - 1
        let count = min(wanted, others.count)
        let start = others.isEmpty ? 0 : ((day % others.count) + others.count) % others.count
        let picks = (0..<count).map { others[(start + $0) % others.count] }

        var cards: [SpellID]
        if let hero {
            // Hero in the middle of three; with fewer, it leads.
            cards = picks.count == 2 ? [picks[0], hero, picks[1]] : [hero] + picks
        } else {
            cards = picks
        }
        let rest = visible.filter { !cards.contains($0) }
        return Draw(cards: cards, rest: rest)
    }
}

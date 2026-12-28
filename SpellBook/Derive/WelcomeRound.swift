import Foundation

/// The lamp's one trip around the iPad's table after launch: where it goes and what ends it.
/// Spec: `docs/spells/home-table-ipad.md`.
nonisolated struct WelcomeRound: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case waiting, going, over
    }

    /// What ends the round for good.
    enum End: CaseIterable, Sendable {
        case touch, pointer, key, page, editing, leftApp, noMotion
    }

    /// How long the table lies still before the lamp sets off.
    static let stillness = Duration.milliseconds(1500)
    /// The way to the next object, and the whole time spent on it, the way included.
    static let glide = Duration.milliseconds(1200)
    static let stop = Duration.milliseconds(2900)

    private static let order: [TableObject] = [
        .spell(.passport), .spell(.impossibleDay), .spell(.spin), .spell(.wideWorld), .spell(.lastTrip), .allPhotos,
        .spell(.livePortraits), .spell(.peopleOverTime), .spell(.yearsAgoToday), .spell(.silver),
        .spell(.colorOfYear), .today,
    ]

    /// The objects it visits, back to Today at the end. A table with only Today has no round.
    static func stops(_ present: [TableObject]) -> [TableObject] {
        let stops = order.filter(Set(present).contains)
        return stops == [.today] ? [] : stops
    }

    private(set) var phase = Phase.waiting

    /// Sets off. False when the round has already run or ended.
    mutating func start() -> Bool {
        guard phase == .waiting else { return false }
        phase = .going
        return true
    }

    mutating func finish() { phase = .over }

    /// Ends the round. Returns where the lamp should be left instead of where it was going, if anywhere.
    mutating func end(_ end: End) -> TableObject? {
        guard phase != .over else { return nil }
        phase = .over
        return end == .leftApp ? .today : nil
    }
}

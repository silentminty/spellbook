import Foundation

/// The time an idle movement is drawn for. It stands still while the movement rests and then goes on from there,
/// so nothing jumps.
nonisolated struct RestingClock: Equatable, Sendable {
    /// How long it has rested before.
    private var rested: TimeInterval = 0
    private var restingSince: Date?

    /// Starts or ends a rest. Saying the same thing twice changes nothing.
    mutating func rest(_ rests: Bool, at date: Date) {
        if rests {
            if restingSince == nil { restingSince = date }
        } else if let since = restingSince {
            rested += date.timeIntervalSince(since)
            restingSince = nil
        }
    }

    func time(at date: Date) -> TimeInterval {
        (restingSince ?? date).timeIntervalSinceReferenceDate - rested
    }
}

/// When the light sweeps over a card: at the start of every period.
nonisolated struct SheenRhythm: Equatable, Sendable {
    static let sweep: TimeInterval = 1.1
    let period: TimeInterval

    /// How far the light is across the card, from 0 to 1. Nil between two sweeps.
    func progress(at time: TimeInterval) -> Double? {
        let into = phase(at: time)
        return into < Self.sweep ? into / Self.sweep : nil
    }

    /// Seconds until the sweep that is on its way ends. 0 between two sweeps.
    func untilEnd(at time: TimeInterval) -> TimeInterval {
        max(0, Self.sweep - phase(at: time))
    }

    /// Seconds until the next sweep starts. 0 during one.
    func untilNext(at time: TimeInterval) -> TimeInterval {
        let into = phase(at: time)
        return into < Self.sweep ? 0 : period - into
    }

    private func phase(at time: TimeInterval) -> TimeInterval {
        let into = time.truncatingRemainder(dividingBy: period)
        return into < 0 ? into + period : into
    }
}

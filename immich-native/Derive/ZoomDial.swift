import Foundation

/// When the iPhone dial shows the Library zoom levels instead of the sections.
///
/// The dial switches to Years · Months · Days while the All photos grid scrolls (or the
/// scrubber is dragged) and for a moment after, so the levels are in reach exactly when
/// someone is moving through the library. Touching the dial keeps it on the levels.
/// The view runs the timer: after `waitingToReturn` becomes true it waits `lingerDelay`
/// and calls `lingerExpired()`; any new scroll or touch changes `generation`, which restarts that wait.
struct ZoomDialPhase: Equatable {
    /// How long the levels stay after scrolling stops.
    static let lingerDelay: Duration = .milliseconds(1500)

    private(set) var scrolling = false
    private(set) var touching = false
    /// The levels were already up when the touch began; only then does touching hold them.
    private var touchHoldsLevels = false
    private(set) var lingering = false
    /// Changes on every event that should restart the return timer.
    private(set) var generation = 0

    var showsLevels: Bool { scrolling || lingering || (touching && touchHoldsLevels) }
    /// True while the return timer should be running.
    var waitingToReturn: Bool { lingering && !scrolling && !touching }

    mutating func scroll(_ active: Bool) {
        guard active != scrolling else { return }
        scrolling = active
        lingering = !active
        generation += 1
    }

    mutating func touch(_ active: Bool) {
        guard active != touching else { return }
        let wasShowing = showsLevels
        if active { touchHoldsLevels = wasShowing }
        touching = active
        generation += 1
        // Touching or letting go of the sections dial must not flip it to the levels.
        if !active { lingering = wasShowing }
    }

    mutating func lingerExpired() { lingering = false }
}

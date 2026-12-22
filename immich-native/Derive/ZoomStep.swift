import Foundation

/// What a pinch does in All photos: Days ↔ Months ↔ Years ↔ jump list, both ways.
/// The jump list sits one step beyond Years.
nonisolated enum ZoomStep: Equatable {
    enum Surface: Equatable { case grid(ZoomLevel), jumpList }
    enum Pinch { case out, `in` }

    /// Show this grid level.
    case level(ZoomLevel)
    /// Open the jump list.
    case jumpList

    /// The result of a pinch, or nil when nothing happens (pinching in on Days is the Viewer's job,
    /// handled by the grid; pinching out on the jump list has nowhere to go).
    static func after(_ pinch: Pinch, at surface: Surface) -> ZoomStep? {
        switch (pinch, surface) {
        case (.out, .grid(.days)): .level(.months)
        case (.out, .grid(.months)): .level(.years)
        case (.out, .grid(.years)): .jumpList
        case (.out, .jumpList): nil
        case (.in, .jumpList): .level(.years)
        case (.in, .grid(.years)): .level(.months)
        case (.in, .grid(.months)): .level(.days)
        case (.in, .grid(.days)): nil
        // The 5-across Months level belongs to the All photos grid, which has its own pinch; `TimelineGrid` never shows it.
        case (_, .grid(.months5)): nil
        }
    }
}

/// How the grid looks while a pinch is under way and right after it changes level.
nonisolated enum PinchCurve {
    /// The scale shown for a pinch magnification. Zooming in follows the fingers (up to 2.4×); zooming
    /// out gives half as much, so the grid never shrinks into a small card in the middle of the screen.
    static func shown(_ magnification: Double) -> Double {
        magnification >= 1 ? min(2.4, magnification) : max(0.7, 1 - (1 - magnification) * 0.5)
    }

    /// The scale the new level starts at so its tiles match the size the old tiles had at release,
    /// then it settles to 1. Tile size goes as 1 / columns.
    static func handoff(shown: Double, fromColumns: Int, toColumns: Int) -> Double {
        guard fromColumns > 0, toColumns > 0 else { return 1 }
        return min(3, max(0.5, shown * Double(toColumns) / Double(fromColumns)))
    }
}

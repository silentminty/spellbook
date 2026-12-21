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
        }
    }
}

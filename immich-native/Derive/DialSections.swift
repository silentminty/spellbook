import Foundation

/// Which sections the iPhone dial shows, and where a swipe goes.
///
/// Library and Home are always there. People and Places leave the dial when we
/// know they would be empty; until the stores have loaded we don't know, so they
/// stay and the dial doesn't jump at launch.
enum DialSections {
    /// Dial order, left to right.
    static let all = AppSection.phoneBar

    static func visible(
        peopleLoaded: Bool,
        namedPeopleCount: Int,
        libraryLoaded: Bool,
        geotaggedCount: Int
    ) -> [AppSection] {
        all.filter { section in
            switch section {
            case .people: !(peopleLoaded && namedPeopleCount == 0)
            case .places: !(libraryLoaded && geotaggedCount == 0)
            default: true
            }
        }
    }

    /// The section to show now: `current` if it is still on the dial, otherwise Home.
    /// Sections the dial never offers (Search, Trash, …) are left alone.
    static func resolved(current: AppSection, visible: [AppSection]) -> AppSection {
        guard all.contains(current), !visible.contains(current) else { return current }
        return .home
    }

    /// The item `offset` steps from `current` on a dial (sections or zoom levels), or nil at either end.
    static func neighbor<Item: Equatable>(of current: Item, offset: Int, in visible: [Item]) -> Item? {
        guard let i = visible.firstIndex(of: current) else { return nil }
        return visible[safe: i + offset]
    }
}

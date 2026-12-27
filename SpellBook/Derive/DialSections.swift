import Foundation

/// Which sections the iPhone dial shows, and where a swipe goes.
enum DialSections {
    static func showsPeople(loaded: Bool, namedCount: Int) -> Bool {
        !loaded || namedCount > 0
    }

    static func visible(peopleLoaded: Bool, namedPeopleCount: Int) -> [AppSection] {
        AppSection.phoneBar.filter { $0 != .people || showsPeople(loaded: peopleLoaded, namedCount: namedPeopleCount) }
    }

    /// The section to show now: `current` if it is still on the dial, otherwise Home.
    static func resolved(current: AppSection, visible: [AppSection]) -> AppSection {
        guard AppSection.phoneBar.contains(current), !visible.contains(current) else { return current }
        return .home
    }

    /// The item `offset` steps from `current` on a dial (sections or zoom levels), or nil at either end.
    static func neighbor<Item: Equatable>(of current: Item, offset: Int, in visible: [Item]) -> Item? {
        guard let i = visible.firstIndex(of: current) else { return nil }
        return visible[safe: i + offset]
    }
}

extension AppSection {
    /// Keep the visible page and its way back when a dial section becomes a page on Home.
    func homePath(above pages: [Route]) -> [Route] {
        switch self {
        case .allPhotos: [.allPhotos] + pages
        case .people: [.people(nil)] + pages
        case .home, .search: pages
        }
    }
}

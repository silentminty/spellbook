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
    /// Sections the dial never offers (Search, Trash, …) are left alone.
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

/// The iPad's main sections and recent saved trips.
enum SidebarSections {
    static func visible(showsPeople: Bool, showsAtlas: Bool, showsEchoes: Bool) -> [AppSection] {
        let sections: [AppSection] = [.home, .allPhotos, .people, .atlas, .play, .search]
        return sections.filter { section in
            switch section {
            case .people: showsPeople
            case .atlas: showsAtlas
            case .play: showsEchoes && !SpellID.shelved.contains(.play)
            default: true
            }
        }
    }

    static func recentTrips(_ trips: [SavedTrip]) -> ArraySlice<SavedTrip> {
        trips.sorted { SavedTrip.precedes($1, $0) }.prefix(5)
    }
}

import Foundation

/// What stands above one search's photos (see `SearchShape`). Nothing here asks the Immich server for anything: a
/// person's photos are the list `SearchFollowing` has, and the rest is the library.
@Observable final class SearchShaping {
    /// The years, with the search they were counted for.
    private(set) var person: (id: String, selection: SearchFollowUps.Selection, years: [SearchShape.Year])?
    /// The map, with the search it was made for.
    private(set) var place: (selection: SearchFollowUps.Selection, map: SearchShape.Place, trips: [SavedTrip])?

    /// The one person a search is about, if it is about exactly one.
    static func person(in selection: SearchFollowUps.Selection?) -> String? {
        selection?.people.count == 1 ? selection?.people.first : nil
    }

    /// The one place, if nobody is selected: the city, or else the state or the country.
    static func place(in selection: SearchFollowUps.Selection?) -> SearchShape.Area? {
        guard let selection, selection.people.isEmpty else { return nil }
        if let city = selection.cities.first { return .init(kind: .city, name: city) }
        if let state = selection.states.first { return .init(kind: .state, name: state) }
        return selection.countries.first.map { .init(kind: .country, name: $0) }
    }

    /// Cancel the task when anything it was given changes: a late answer is then dropped.
    func count(
        _ id: String, photos: [PersonAsset], selection: SearchFollowUps.Selection, removed: Set<String>,
        favorites: [String: Bool], selected: Int?
    ) async {
        let years = await Self.years(photos, selection, removed, favorites, selected)
        guard !Task.isCancelled else { return }
        person = (id, selection, years)
    }

    /// `trips` are the saved ones, and `library` sorts the photos out for finding theirs.
    func map(
        _ area: SearchShape.Area, in assets: [Asset], selection: SearchFollowUps.Selection, removed: Set<String>,
        favorites: [String: Bool], trips: [SavedTrip], library: () async -> TripSuggestions.Library
    ) async {
        let map = await Self.make(area, assets, selection, removed, favorites)
        guard !Task.isCancelled else { return }
        guard let map else { return place = nil }
        // The map shows without waiting for the trips.
        let before = place?.selection == selection ? place?.trips ?? [] : []
        place = (selection, map, before)
        guard !trips.isEmpty else { return place = (selection, map, []) }
        let prepared = await library()
        guard !Task.isCancelled else { return }
        let found = await Self.touching(map.photoIDs, trips, prepared)
        guard !Task.isCancelled else { return }
        place = (selection, map, found)
    }

    @concurrent nonisolated private static func years(
        _ photos: [PersonAsset], _ selection: SearchFollowUps.Selection, _ removed: Set<String>,
        _ favorites: [String: Bool], _ selected: Int?
    ) async -> [SearchShape.Year] {
        SearchShape.years(
            of: photos, selection: selection, removed: removed, favorites: favorites, selected: selected)
    }

    @concurrent nonisolated private static func make(
        _ area: SearchShape.Area, _ assets: [Asset], _ selection: SearchFollowUps.Selection, _ removed: Set<String>,
        _ favorites: [String: Bool]
    ) async -> SearchShape.Place? {
        SearchShape.place(area, in: assets, selection: selection, removed: removed, favorites: favorites)
    }

    @concurrent nonisolated private static func touching(
        _ photoIDs: Set<String>, _ saved: [SavedTrip], _ library: TripSuggestions.Library
    ) async -> [SavedTrip] {
        SearchShape.trips(saved, touching: photoIDs) { TripStory.photos(of: $0, library: library) }
    }
}

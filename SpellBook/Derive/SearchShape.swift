import CoreGraphics
import Foundation

/// What stands above a search's photos: one person's years, or one city, state or country on a drawn map. Plain values in, plain values
/// out, from what the app already has.
nonisolated enum SearchShape {
    static let yearLimit = 7
    static let tripLimit = 2
    private static let roundLimit = 3
    private static let lightLimit = 40
    /// Board points: photos this close share a light, and round photos stand at least this far apart.
    private static let cell: CGFloat = 30
    private static let roundSpacing: CGFloat = 60

    // MARK: The person

    struct Year: Identifiable, Sendable {
        let year: Int
        let cover: PersonAsset
        var id: Int { year }
    }

    /// The years of a person's photos that match `selection`, oldest first: the latest `yearLimit` of them, and the
    /// `selected` one among them however old it is. `selection` asks for no year of its own.
    static func years(
        of photos: [PersonAsset], selection: SearchFollowUps.Selection, removed: Set<String>,
        favorites: [String: Bool], selected: Int?
    ) -> [Year] {
        var best: [Int: (cover: SearchBubbles.Best, photos: [String: PersonAsset])] = [:]
        // The list is oldest first, and the cover is picked from the newest.
        for photo in photos.reversed() {
            let asset = photo.asset
            guard !asset.isTrashed, !removed.contains(asset.id), selection.holds(asset) else { continue }
            let local = asset.localDate
            // A winter belongs to the year it begins in, as "winter 2025" does.
            let season = selection.everyYear.first { $0.contains(local) }
            let year = LocalClock.year(season?.lowerBound ?? local)
            best[year, default: (.init(), [:])].cover.add(asset, favorite: favorites[asset.id] ?? asset.isFavorite)
            best[year]?.photos[asset.id] = photo
        }
        var years = best.keys.sorted().suffix(yearLimit).map(\.self)
        if let selected, best[selected] != nil, !years.contains(selected) { years[0] = selected }
        return years.compactMap { year in
            guard let found = best[year], let cover = found.cover.asset.flatMap({ found.photos[$0.id] }) else {
                return nil
            }
            return Year(year: year, cover: cover)
        }
    }

    // MARK: The place

    /// A city, state or country that a search is about.
    struct Area: Hashable, Sendable {
        enum Kind: Sendable { case city, state, country }
        let kind: Kind
        let name: String

        /// Photos further than this from the middle belong to another place of the same name: a state's photos are
        /// found by the names of its cities. The country is known for each photo. Alaska needs the room.
        fileprivate var reachKm: Double? {
            switch kind {
            case .city: 40
            case .state: 1300
            case .country: nil
            }
        }

        /// The least ground the map shows across.
        fileprivate var minimumWidthKm: Double {
            switch kind {
            case .city: 4
            case .state: 150
            case .country: 400
            }
        }
    }

    struct Light: Sendable {
        /// Where it is on the board (`TripBoard.size`).
        let point: CGPoint
        let count: Int
        let place: GeoPoint
        let photo: Asset
    }

    struct Place: Sendable {
        let area: Area
        let board: TripBoard
        /// The biggest first.
        let lights: [Light]
        /// The lights that show a round photo.
        let rounds: [Light]
        /// The photos it was made from, for finding the trips that touch them.
        let photoIDs: Set<String>

        var spot: AtlasSpot? {
            lights.first.map {
                if area.kind == .city { return AtlasSpot(assetID: $0.photo.id, place: $0.place, hasTown: true) }
                // All of it, as the card shows it.
                return AtlasSpot(assetID: $0.photo.id, place: board.middle, hasTown: false, width: board.widthKm)
            }
        }
    }

    /// The place's photos that match `selection`, on a map. Nil when none of them has a location. It reads the whole
    /// library, so call it off the main actor.
    static func place(
        _ area: Area, in assets: [Asset], selection: SearchFollowUps.Selection, removed: Set<String>,
        favorites: [String: Bool]
    ) -> Place? {
        var located: [(asset: Asset, place: GeoPoint)] = []
        for asset in assets where !removed.contains(asset.id) && selection.holds(asset) {
            if let place = Atlas.location(of: asset) { located.append((asset, place)) }
        }
        guard let first = located.first?.place else { return nil }
        // Longitudes are counted from the first photo, so that a place on the date line stays in one piece.
        func east(_ place: GeoPoint) -> Double { AtlasProjection.wrappedLongitude(place.lon - first.lon) }
        func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        let center = GeoPoint(
            lat: middle(located.map(\.place.lat)),
            lon: AtlasProjection.wrappedLongitude(first.lon + middle(located.map { east($0.place) })))
        // Another place of the same name far away stays off the map.
        let near = area.reachKm.map { reach in located.filter { $0.place.distanceKm(to: center) < reach } } ?? located
        let framed = near.isEmpty ? located : near
        let lats = framed.map(\.place.lat)
        let lons = framed.map { AtlasProjection.wrappedLongitude($0.place.lon - center.lon) }
        let corners = [(lats.min()!, lons.min()!), (lats.max()!, lons.max()!)].map {
            GeoPoint(lat: $0.0, lon: AtlasProjection.wrappedLongitude(center.lon + $0.1))
        }
        let board = TripBoard(points: corners, route: [], minimumWidthKm: area.minimumWidthKm)

        struct Cell {
            var count = 0
            var x = 0.0, y = 0.0, lat = 0.0, lon = 0.0
            var best = SearchBubbles.Best()
        }
        var cells: [Int: Cell] = [:]
        for (asset, place) in framed {
            let point = board.point(of: place)
            let key = Int((point.y / cell).rounded(.down)) * 1000 + Int((point.x / cell).rounded(.down))
            var found = cells[key] ?? Cell()
            found.count += 1
            found.x += point.x
            found.y += point.y
            found.lat += place.lat
            found.lon += AtlasProjection.wrappedLongitude(place.lon - center.lon)
            // The library is newest first.
            found.best.add(asset, favorite: favorites[asset.id] ?? asset.isFavorite)
            cells[key] = found
        }
        let lights = cells.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.prefix(lightLimit)
            .compactMap { _, found -> Light? in
                guard let photo = found.best.asset else { return nil }
                let count = Double(found.count)
                return Light(
                    point: CGPoint(x: found.x / count, y: found.y / count), count: found.count,
                    place: GeoPoint(
                        lat: found.lat / count,
                        lon: AtlasProjection.wrappedLongitude(center.lon + found.lon / count)),
                    photo: photo)
            }
        var rounds: [Light] = []
        for light in lights where rounds.count < roundLimit {
            let isClear = rounds.allSatisfy {
                hypot($0.point.x - light.point.x, $0.point.y - light.point.y) >= roundSpacing
            }
            if isClear { rounds.append(light) }
        }
        let its = area.kind == .state ? framed : located
        return Place(area: area, board: board, lights: lights, rounds: rounds, photoIDs: Set(its.map(\.asset.id)))
    }

    /// The saved trips that have one of `photoIDs`, newest first, at most `tripLimit`. `photos` gives a trip's photos.
    static func trips(
        _ saved: [SavedTrip], touching photoIDs: Set<String>, photos: (SavedTrip) -> [Asset]
    ) -> [SavedTrip] {
        var out: [SavedTrip] = []
        for trip in saved.sorted(by: { SavedTrip.precedes($1, $0) }) where out.count < tripLimit {
            if photos(trip).contains(where: { photoIDs.contains($0.id) }) { out.append(trip) }
        }
        return out
    }

    // MARK: Newest first

    /// By how many rows the photo that began row `row` of a grid has moved down, now that others have joined it.
    static func rowsAdded(above row: Int, columns: Int, from old: [String], to new: [String]) -> Int {
        let first = row * columns
        guard row > 0, new.count > old.count, old.indices.contains(first), let now = new.firstIndex(of: old[first])
        else { return 0 }
        return now / columns - row
    }

    // MARK: Words

    /// `text` without the year it asks for: a season, month or Christmas stays. `chips` are what the parser made of it.
    static func words(withoutYearIn text: String, chips: [SearchChip]) -> String {
        var words = text.split(separator: " ").map(String.init)
        for chip in chips {
            guard case .date = chip.kind else { continue }
            for part in chip.phrase.lowercased().split(separator: " ").map(String.init).reversed()
            where part != "every" && !QueryParser.isRecurring(part) {
                if let index = words.lastIndex(where: { QueryParser.bare($0) == part }) { words.remove(at: index) }
            }
        }
        // "may" alone is read as the verb.
        if chips.contains(where: { $0.phrase.lowercased().split(separator: " ").contains("may") }),
            let index = words.firstIndex(where: { QueryParser.bare($0) == "may" }),
            index == 0 || QueryParser.bare(words[index - 1]) != "every"
        {
            words.insert("every", at: index)
        }
        return words.joined(separator: " ")
    }

    /// `yearless` with `year` in it, right after its season or month if it has one, so that they are read together.
    /// `chips` are what the parser made of `yearless`.
    static func words(adding year: Int, to yearless: String, chips: [SearchChip]) -> String {
        var words = yearless.split(separator: " ").map(String.init)
        let recurring = chips.first { if case .everyYear = $0.kind { true } else { false } }
        let season = recurring?.phrase.lowercased().split(separator: " ").last.map(String.init)
        let index = season.flatMap { season in words.lastIndex { QueryParser.bare($0) == season } }
        words.insert(String(year), at: index.map { $0 + 1 } ?? words.count)
        return words.joined(separator: " ")
    }

    /// The year the search asks for: the last date's, if it names one.
    static func year(in chips: [SearchChip]) -> Int? {
        chips.last { if case .date = $0.kind { true } else { false } }.flatMap { Int($0.label.suffix(4)) }
    }
}

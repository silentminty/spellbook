import Foundation

/// The bubbles that go with a selection: who, where and when the photos of everything selected also have. What would
/// give no photos isn't offered. Plain values in, plain values out.
nonisolated enum SearchFollowUps {
    private static let peopleLimit = 4
    private static let cityLimit = 3
    private static let yearLimit = 3
    private static let seasonLimit = 2
    /// For a bubble that no first bubble stands in for, when there are more spots than first bubbles.
    private static let size: CGFloat = 96

    /// What the search asks for that can be counted. Looks and other words can't be, so they aren't in it.
    struct Selection: Hashable, Sendable {
        var people: [String] = []
        var cities: [String] = []
        var states: [String] = []
        /// The cities of the state, in small letters: a photo doesn't know its state.
        var stateCities: Set<String> = []
        var countries: [String] = []
        /// Seasons, months and Christmas without a year: a photo must be in one of them.
        var everyYear: [Range<Date>] = []
        var date: Range<Date>?
        /// "VIDEO" or "IMAGE".
        var type: String?

        /// Nil when nothing in the search can be counted, or not yet: `stateCities` has the cities of the states that
        /// are known.
        init?(chips: [SearchChip], stateCities known: [String: Set<String>] = [:]) {
            for chip in chips {
                switch chip.kind {
                case .person(let id): people.append(id)
                // As the search does it, the last of a kind wins.
                case .city: cities = [chip.label]
                case .state:
                    guard let cities = known[chip.label] else { return nil }
                    states = [chip.label]
                    stateCities = cities
                case .country: countries = [chip.label]
                case .date(let gte, let lt): date = gte..<lt
                case .everyYear(let ranges): everyYear += ranges
                case .type(let value): type = value
                }
            }
            if people.isEmpty && cities.isEmpty && states.isEmpty && countries.isEmpty && everyYear.isEmpty
                && date == nil && type == nil
            {
                return nil
            }
        }

        func holds(_ asset: Asset) -> Bool {
            if let city = cities.first, asset.city?.caseInsensitiveCompare(city) != .orderedSame { return false }
            if !states.isEmpty {
                guard let city = asset.city, stateCities.contains(city.lowercased()) else { return false }
            }
            if let country = countries.first, asset.country?.caseInsensitiveCompare(country) != .orderedSame {
                return false
            }
            if let type, asset.isImage != (type == "IMAGE") { return false }
            if date != nil || !everyYear.isEmpty {
                let taken = asset.localDate
                if let date, !date.contains(taken) { return false }
                if !everyYear.isEmpty, !everyYear.contains(where: { $0.contains(taken) }) { return false }
            }
            return true
        }
    }

    struct Input: Sendable {
        /// What the first bubbles were made from.
        var start: SearchBubbles.Input
        /// The first bubbles: the looks come from them, and the sizes.
        var bubbles: [SearchBubble]
        var selection: Selection
        /// One of the selected people and their photos; nil when nobody is selected.
        var personID: String?
        var personPhotos: [PersonAsset]?
    }

    /// The bubbles for the selection, the likeliest first. It reads the whole library, so call it off the main actor.
    static func make(_ input: Input) -> [SearchBubble] {
        let start = input.start
        let selection = input.selection
        var found = Found(everyYear: selection.everyYear)

        func add(_ asset: Asset) {
            found.add(asset, favorite: start.favorites[asset.id] ?? asset.isFavorite)
        }
        if let photos = input.personPhotos {
            // Their photos with everyone else who is selected in them, too.
            let others = Set(selection.people).subtracting(input.personID.map { [$0] } ?? [])
            for photo in photos.reversed() {
                let asset = photo.asset
                guard !asset.isTrashed, !start.removed.contains(asset.id),
                    others.isSubset(of: photo.otherNamedPersonIDs),
                    selection.holds(asset)
                else { continue }
                add(asset)
                for id in photo.otherNamedPersonIDs { found.people[id, default: 0] += 1 }
            }
        } else {
            for asset in start.assets
            where !asset.isTrashed && !start.removed.contains(asset.id) && selection.holds(asset) {
                add(asset)
            }
        }
        let first = Dictionary(input.bubbles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func bubble(_ kind: SearchBubble.Kind, _ label: String, photo: SearchBubble.Photo?) -> SearchBubble {
            let made = SearchBubble(
                kind: kind, label: label, words: SearchBubbles.words(label), photo: photo, size: size)
            return first[made.id] ?? made
        }

        // People can only be counted in a person's photos. Without one, theirs stay as they are.
        let people: [SearchBubble] =
            if input.personPhotos == nil {
                input.bubbles.filter { if case .person = $0.kind { true } else { false } }
            } else {
                start.people.filter { !$0.name.isEmpty && !selection.people.contains($0.id) }
                    .compactMap { person in found.people[person.id].map { (person, $0) } }
                    .sorted { ($1.1, $0.0.name) < ($0.1, $1.0.name) }
                    .prefix(peopleLimit)
                    .map { bubble(.person(id: $0.0.id), $0.0.name, photo: nil) }
            }

        var cities = found.cities
        // The city the start leaves out, by the whole library, if the selection has it.
        if let home = start.home, let nearest = SearchBubbles.cityNearest(home, in: start) { cities[nearest] = nil }
        for city in selection.cities {
            cities = cities.filter { $0.key.caseInsensitiveCompare(city) != .orderedSame }
        }
        let places = cities.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
            .prefix(cityLimit)
            .map { bubble(.city, $0.key, photo: $0.value.best.bubblePhoto) }

        // A second year would take the first one's place in the search.
        let years =
            selection.date != nil
            ? []
            : found.years.sorted { ($1.value.count, $1.key) < ($0.value.count, $0.key) }
                .prefix(yearLimit)
                .map { bubble(.year, String($0.key), photo: $0.value.best.bubblePhoto) }

        // A season or month that is selected leaves no room for another.
        var seasons: [SearchBubble] = []
        if selection.everyYear.isEmpty {
            let current = SearchBubbles.currentSeason(now: start.now, timeZone: start.timeZone)
            let previous = (current + 3) % 4
            let order =
                [current, previous]
                + [0, 1, 2, 3].filter { $0 != current && $0 != previous }
                .sorted { (found.seasons[$1].count, $0) < (found.seasons[$0].count, $1) }
            seasons = order.filter { found.seasons[$0].count > 0 }.prefix(seasonLimit).map { season in
                bubble(.season, SearchBubbles.seasonNames[season], photo: found.seasons[season].best.bubblePhoto)
            }
        }

        let looks = input.bubbles.filter { $0.kind == .look }

        func take(_ list: [SearchBubble], _ index: Int) -> [SearchBubble] {
            list.indices.contains(index) ? [list[index]] : []
        }
        var out: [SearchBubble] = []
        out += take(people, 0) + take(places, 0) + take(years, 0) + take(people, 1) + take(places, 1)
        out += take(seasons, 0) + take(people, 2) + take(years, 1) + take(places, 2) + take(people, 3)
        out += take(seasons, 1) + take(years, 2)
        return out + looks
    }

    private struct Group {
        var count = 0
        var best = SearchBubbles.Best()

        mutating func add(_ asset: Asset, favorite: Bool) {
            count += 1
            best.add(asset, favorite: favorite)
        }
    }

    /// What the photos of the selection have. They are added newest first.
    private struct Found {
        /// The selected seasons or months, if any.
        let everyYear: [Range<Date>]
        var cities: [String: Group] = [:]
        var years: [Int: Group] = [:]
        var seasons = Array(repeating: Group(), count: 4)
        var people: [String: Int] = [:]

        mutating func add(_ asset: Asset, favorite: Bool) {
            let local = asset.localDate
            let year = LocalClock.year(local)
            // "winter 2025" is the winter that begins in 2025, "2025 winter" the winter days of 2025: a year is offered
            // only for a photo that both have.
            if everyYear.isEmpty
                || everyYear.contains(where: { $0.contains(local) && LocalClock.year($0.lowerBound) == year })
            {
                years[year, default: Group()].add(asset, favorite: favorite)
            }
            seasons[SearchBubbles.season(month: SearchBubbles.month(local))].add(asset, favorite: favorite)
            // The parser doesn't know a city of one or two letters.
            if let city = asset.city, city.count > 2 { cities[city, default: Group()].add(asset, favorite: favorite) }
        }
    }
}

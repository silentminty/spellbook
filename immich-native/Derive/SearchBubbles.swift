import CoreGraphics
import CoreLocation
import Foundation

/// A round photo on Search's start page. A tap adds its words to the search, a second tap takes them out.
nonisolated struct SearchBubble: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case person(id: String)
        case city
        case season
        /// Only among the bubbles that go with a selection.
        case year
        case look
    }

    /// The photo in the bubble. A person's bubble has their face instead.
    struct Photo: Hashable, Codable, Sendable {
        let id: String
        var thumbhash: String?
    }

    let kind: Kind
    /// The name inside: "Maya", "Lisbon", "Summer", "Beach".
    let label: String
    /// What the search field gets: "maya", "lisbon", "summer", "beach".
    let words: String
    var photo: Photo?
    /// Its diameter at the usual text size.
    let size: CGFloat

    var id: String { "\(kind)-\(words)" }

    /// The words of the search that stand for this bubble, or nil when it isn't selected. The text is the only record,
    /// so what was typed selects a bubble as a tap does. `chips` and `remainder` are what `QueryParser` made of it.
    func phrase(in chips: [SearchChip], remainder: String) -> String? {
        switch kind {
        case .person(let id):
            chips.first { $0.kind == .person(id: id) }?.phrase
        case .city:
            chips.first { $0.kind == .city && $0.label.caseInsensitiveCompare(words) == .orderedSame }?.phrase
        case .season:
            seasonPhrase(in: chips)
        case .year:
            // Also in "summer 2025", where taking it out leaves the season.
            chips.contains { chip in
                if case .date = chip.kind {
                    chip.phrase.split(separator: " ").contains(Substring(words))
                } else {
                    false
                }
            } ? words : nil
        case .look:
            remainder.split(separator: " ").contains { QueryParser.bare(String($0)) == words } ? words : nil
        }
    }

    private func seasonPhrase(in chips: [SearchChip]) -> String? {
        for chip in chips {
            switch chip.kind {
            case .date, .everyYear:
                let spoken = chip.phrase.lowercased().split(separator: " ").map(String.init)
                guard let word = spoken.first(where: { $0 == words || (words == "fall" && $0 == "autumn") }) else {
                    continue
                }
                // From "summer 2025" only the season goes, and the year stays.
                let isYear = { (word: String) in word.count == 4 && Int(word) != nil }
                guard spoken.contains(where: isYear) else { return chip.phrase }
                return spoken.first == "every" ? "every \(word)" : word
            default:
                continue
            }
        }
        return nil
    }

    /// `text` without the first run of whole words that reads `phrase`, in any case and with any punctuation.
    static func removing(_ phrase: String, from text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        let taken = phrase.split(separator: " ").map { QueryParser.bare(String($0)) }
        guard !taken.isEmpty, words.count >= taken.count else { return words.joined(separator: " ") }
        let found = (0...(words.count - taken.count)).first { start in
            zip(words[start...], taken).allSatisfy { QueryParser.bare($0) == $1 }
        }
        if let found { words.removeSubrange(found..<(found + taken.count)) }
        return words.joined(separator: " ")
    }
}

extension SearchBubble.Photo {
    nonisolated init(asset: Asset) { self.init(id: asset.id, thumbhash: asset.thumbhash) }
}

/// Which bubbles Search starts with.
nonisolated enum SearchBubbles {
    static let limit = 11
    /// The words of the looks. Each gets a bubble once a search has found a photo of it.
    static let looks = ["beach", "snow", "night", "birthday", "flowers", "food"]

    /// Diameters by how likely a bubble is: the first person, the second, and so on. A bubble's size doesn't depend on
    /// which others there are, so one that comes later doesn't resize the rest.
    private static let personSizes: [CGFloat] = [132, 108, 96, 88]
    private static let placeSizes: [CGFloat] = [140, 112, 92]
    private static let seasonSizes: [CGFloat] = [112, 88]
    private static let lookSizes: [CGFloat] = [108, 100, 96, 92, 88, 84]

    struct Input: Sendable {
        /// The library, newest first.
        var assets: [Asset]
        var removed: Set<String> = []
        var favorites: [String: Bool] = [:]
        /// Named people, most photos first.
        var people: [PersonInfo]
        /// People opened lately, latest first.
        var recentPeople: [String] = []
        var home: GeoPoint?
        /// The photos the looks searches found, best first.
        var looks: [String: [SearchBubble.Photo]] = [:]
        var now: Date = Date()
        var timeZone: TimeZone = .current
    }

    /// The bubbles, the likeliest first. It reads the whole library, so call it off the main actor.
    static func make(_ input: Input) -> [SearchBubble] {
        let library = read(input)
        let people = people(input)
        let places = places(library, home: input.home)
        let seasons = seasons(library, now: input.now, timeZone: input.timeZone)
        let looks = looks(input)

        func take(_ list: [SearchBubble], _ index: Int) -> [SearchBubble] {
            list.indices.contains(index) ? [list[index]] : []
        }
        var out: [SearchBubble] = []
        out += take(people, 0) + take(places, 0) + take(seasons, 0) + take(people, 1) + take(places, 1)
        out += take(people, 2) + take(seasons, 1) + take(places, 2) + take(people, 3)
        out += looks
        return Array(out.prefix(limit))
    }

    // MARK: People

    private static func people(_ input: Input) -> [SearchBubble] {
        let named = input.people.filter { !$0.name.isEmpty }
        let recent = input.recentPeople.compactMap { id in named.first { $0.id == id } }
        var seen = Set<String>()
        return (recent + named).filter { seen.insert($0.id).inserted }.prefix(personSizes.count).enumerated().map {
            index, person in
            SearchBubble(
                kind: .person(id: person.id), label: person.name, words: words(person.name), size: personSizes[index])
        }
    }

    static func words(_ name: String) -> String {
        name.lowercased().split(separator: " ").joined(separator: " ")
    }

    // MARK: The library

    /// A favorite if there is one, else the newest; a photo before a video.
    struct Best {
        private var favorite: Asset?
        private var photo: Asset?
        private var any: Asset?

        /// The assets come newest first.
        mutating func add(_ asset: Asset, favorite isFavorite: Bool) {
            if isFavorite, asset.isImage, favorite == nil { favorite = asset }
            if asset.isImage, photo == nil { photo = asset }
            if any == nil { any = asset }
        }

        var asset: Asset? { favorite ?? photo ?? any }
        var bubblePhoto: SearchBubble.Photo? { asset.map(SearchBubble.Photo.init(asset:)) }
    }

    /// The middle of the places where a city's photos were taken.
    private struct Center {
        private var latitude = 0.0
        private var longitude = 0.0
        private var located = 0

        mutating func add(_ asset: Asset) {
            guard let coordinate = asset.coordinate else { return }
            latitude += coordinate.latitude
            longitude += coordinate.longitude
            located += 1
        }

        var point: GeoPoint? {
            located > 0 ? GeoPoint(lat: latitude / Double(located), lon: longitude / Double(located)) : nil
        }
    }

    private struct City {
        var count = 0
        var center = Center()
        var best = Best()
    }

    private struct Library {
        var cities: [String: City] = [:]
        var seasons = Array(repeating: Best(), count: 4)
    }

    private static func read(_ input: Input) -> Library {
        var library = Library()
        for asset in input.assets where !asset.isTrashed && !input.removed.contains(asset.id) {
            let favorite = input.favorites[asset.id] ?? asset.isFavorite
            library.seasons[season(month: month(asset.localDate))].add(asset, favorite: favorite)
            // The parser doesn't know a city of one or two letters.
            guard let name = asset.city, name.count > 2 else { continue }
            var city = library.cities[name, default: City()]
            city.count += 1
            city.center.add(asset)
            city.best.add(asset, favorite: favorite)
            library.cities[name] = city
        }
        return library
    }

    private static func places(_ library: Library, home: GeoPoint?) -> [SearchBubble] {
        var cities = library.cities
        if let home, let nearest = nearest(home, among: cities.mapValues(\.center)) { cities[nearest] = nil }
        let ranked = cities.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
        return ranked.prefix(placeSizes.count).enumerated().map { index, city in
            SearchBubble(
                kind: .city, label: city.key, words: words(city.key), photo: city.value.best.bubblePhoto,
                size: placeSizes[index])
        }
    }

    private static func nearest(_ home: GeoPoint, among cities: [String: Center]) -> String? {
        let distances = cities.compactMap { name, center -> (name: String, distance: Double)? in
            center.point.map { (name, $0.distanceKm(to: home)) }
        }
        return distances.min(by: { ($0.distance, $0.name) < ($1.distance, $1.name) })?.name
    }

    /// The city nearest home in the whole library, which isn't offered. It reads the whole library.
    static func cityNearest(_ home: GeoPoint, in input: Input) -> String? {
        var cities: [String: Center] = [:]
        for asset in input.assets where !asset.isTrashed && !input.removed.contains(asset.id) {
            guard let name = asset.city, name.count > 2 else { continue }
            cities[name, default: Center()].add(asset)
        }
        return nearest(home, among: cities)
    }

    // MARK: Seasons

    static let seasonNames = ["Spring", "Summer", "Fall", "Winter"]

    /// 0 spring (March to May), 1 summer, 2 fall, 3 winter (December to February).
    static func season(month: Int) -> Int { (month + 9) % 12 / 3 }

    /// The month of a wall-clock date (see `LocalClock`), without the calendar: it is asked for every photo.
    static func month(_ local: Date) -> Int {
        // Days since March 1 of year 0, then the Gregorian calendar by hand.
        let day = Int((local.timeIntervalSince1970 / 86_400).rounded(.down)) + 719_468
        let dayOfEra = ((day % 146_097) + 146_097) % 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let fromMarch = (5 * dayOfYear + 2) / 153
        return fromMarch < 10 ? fromMarch + 3 : fromMarch - 9
    }

    static func currentSeason(now: Date, timeZone: TimeZone) -> Int {
        let local = LocalClock.local(fromUTC: now, offsetHours: Double(timeZone.secondsFromGMT(for: now)) / 3600)
        return season(month: month(local))
    }

    private static func seasons(_ library: Library, now: Date, timeZone: TimeZone) -> [SearchBubble] {
        let current = currentSeason(now: now, timeZone: timeZone)
        let both = [current, (current + 3) % 4].compactMap { index -> (name: String, photo: SearchBubble.Photo)? in
            library.seasons[index].bubblePhoto.map { (seasonNames[index], $0) }
        }
        return both.enumerated().map { index, season in
            SearchBubble(
                kind: .season, label: season.name, words: words(season.name), photo: season.photo,
                size: seasonSizes[index])
        }
    }

    // MARK: Looks

    private static func looks(_ input: Input) -> [SearchBubble] {
        var used = Set<String>()
        var out: [SearchBubble] = []
        for look in looks {
            // Two looks that found the same photo show different ones where they can.
            let kept = (input.looks[look] ?? []).filter { !input.removed.contains($0.id) }
            guard let photo = kept.first(where: { !used.contains($0.id) }) ?? kept.first else { continue }
            used.insert(photo.id)
            out.append(
                SearchBubble(
                    kind: .look, label: look.capitalized, words: look, photo: photo,
                    size: lookSizes[out.count]))
        }
        return out
    }
}

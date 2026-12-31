import CoreGraphics
import CoreLocation
import Foundation

/// A round photo on Search's start page. A tap adds its words to the search, a second tap takes them out.
nonisolated struct SearchBubble: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case person(id: String)
        case city
        /// A stretch of every year. Only Christmas has a bubble: most photos of a season don't look like it.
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
    /// The name inside: "Maya", "Lisbon", "Christmas", "Beach".
    let label: String
    /// What the search field gets: "maya", "lisbon", "christmas", "beach".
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
    nonisolated enum Amount: Sendable {
        case phone, pad

        var limit: Int { self == .pad ? 18 : 11 }
        var peopleLimit: Int { self == .pad ? 6 : 4 }
        var placeLimit: Int { self == .pad ? 5 : 3 }
        var yearLimit: Int { self == .pad ? 5 : 3 }
        var looksPerDay: Int { self == .pad ? 4 : 2 }
        var asksPerDay: Int { self == .pad ? 12 : 8 }
    }

    /// The words that are looks. The day's picks get a bubble (`SearchLooksStore`).
    static let looks = SearchLooks.words

    /// Diameters. A bubble's size doesn't depend on which others there are, so one that comes later doesn't resize the
    /// rest.
    private static let personSizes: [CGFloat] = [132, 108, 88, 88]
    private static let placeSizes: [CGFloat] = [140, 92, 88]
    private static let todaySize: CGFloat = 112
    private static let tripSize: CGFloat = 112
    private static let surpriseSize: CGFloat = 96
    private static let lookSizes: [CGFloat] = [108, 100, 96, 96]

    /// "This time of year" is this many days either way.
    private static let aroundDays = 3
    /// A trip is recent for four weeks.
    private static let recentDays = 28.0
    /// A place closer to home than this is no trip.
    private static let awayKm = 80.0
    /// The fewest photos for this time of year or a trip, and for a surprise.
    private static let fewPhotos = 3
    private static let manyPhotos = 10

    struct Input: Sendable {
        /// The library, newest first.
        var assets: [Asset]
        var amount: Amount = .phone
        var removed: Set<String> = []
        var favorites: [String: Bool] = [:]
        /// Named people, most photos first.
        var people: [PersonInfo]
        /// People opened lately, latest first.
        var recentPeople: [String] = []
        var home: GeoPoint?
        /// The photos the looks searches found, best first.
        var looks: [String: [SearchBubble.Photo]] = [:]
        var habits = SearchHabits.Summary()
        var now: Date = Date()
        var timeZone: TimeZone = .current
    }

    /// The bubbles, the likeliest first: about half are the same every day (people and places), and half
    /// change with the day (this time of year, a recent trip, a surprise, looks). It reads the whole library, so call it
    /// off the main actor.
    static func make(_ input: Input) -> [SearchBubble] {
        let local = LocalClock.local(
            fromUTC: input.now, offsetHours: Double(input.timeZone.secondsFromGMT(for: input.now)) / 3600)
        let library = read(input, today: local)
        let day = LocalClock.dayKey(local)
        let home = input.home
        let homeCity = home.flatMap { nearest($0, among: library.cities.mapValues(\.center)) }
        let people = people(input)
        let places = places(library, without: homeCity, often: input.habits.often, amount: input.amount)
        let looks = looks(input)

        // Each of these leaves out what is there already.
        var named = Set(places.prefix(3).map(\.label))
        if let homeCity { named.insert(homeCity) }
        let isAway = { (city: City) in
            guard let home, let center = city.center.point else { return false }
            return center.distanceKm(to: home) > awayKm
        }
        let today = christmas(library, today: local) ?? thisTimeOfYear(library, without: named, isAway: isAway)
        if let today { named.insert(today.label) }
        let trip = recentTrip(library, without: named, isAway: isAway)
        if let trip { named.insert(trip.label) }
        let surprises = surprises(
            input, library, today: local, day: day, without: named, people: people, places: places)

        func take(_ list: [SearchBubble], _ index: Int) -> [SearchBubble] {
            list.indices.contains(index) ? [list[index]] : []
        }
        var out: [SearchBubble] = []
        out += take(people, 0) + take(places, 0) + [today].compactMap(\.self) + take(people, 1)
        out += [trip, surprises.first].compactMap(\.self) + take(people, 2) + take(places, 1) + take(places, 2)
        out += looks.prefix(Amount.phone.looksPerDay)
        // A day without a trip or a surprise has room for one more.
        out += take(people, 3)
        var seen = Set<String>()
        out = Array(out.filter { seen.insert($0.id).inserted }.prefix(Amount.phone.limit))
        guard input.amount == .pad else { return out }

        // Keep the phone's choices, including its surprise. A trip or surprise may be among the next places or people.
        seen = Set(out.map(\.id))
        func add(_ candidates: [SearchBubble], upTo count: Int) {
            var left = min(count, input.amount.limit - out.count)
            for bubble in candidates where left > 0 && seen.insert(bubble.id).inserted {
                out.append(bubble)
                left -= 1
            }
        }
        add(Array(looks.dropFirst(Amount.phone.looksPerDay)), upTo: Amount.pad.looksPerDay - Amount.phone.looksPerDay)
        add(people, upTo: 3)
        add(places, upTo: 2)
        add(Array(surprises.dropFirst()), upTo: 1)
        add(people, upTo: input.amount.limit - out.count)
        add(places, upTo: input.amount.limit - out.count)
        return out
    }

    // MARK: People

    /// Someone who is searched for often first, but only one, so that habits don't crowd out the rest. Then the ones
    /// opened lately, then by number of photos.
    private static func people(_ input: Input) -> [SearchBubble] {
        let named = input.people.filter { !$0.name.isEmpty }
        let often = input.habits.often.lazy.compactMap { habit in
            if case .person(let id) = habit.term { named.first { $0.id == id } } else { nil }
        }.first
        let recent = input.recentPeople.compactMap { id in named.first { $0.id == id } }
        var seen = Set<String>()
        return ([often].compactMap(\.self) + recent + named).filter { seen.insert($0.id).inserted }
            .prefix(input.amount == .pad ? input.amount.limit : personSizes.count).enumerated().map {
                bubble($1, size: personSizes.indices.contains($0) ? personSizes[$0] : 88)
            }
    }

    private static func bubble(_ person: PersonInfo, size: CGFloat) -> SearchBubble {
        SearchBubble(kind: .person(id: person.id), label: person.name, words: words(person.name), size: size)
    }

    private static func bubble(_ name: String, photo: SearchBubble.Photo?, size: CGFloat) -> SearchBubble {
        SearchBubble(kind: .city, label: name, words: words(name), photo: photo, size: size)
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

    private struct Tally {
        var count = 0
        var best = Best()

        mutating func add(_ asset: Asset, favorite: Bool) {
            count += 1
            best.add(asset, favorite: favorite)
        }
    }

    private struct City {
        /// When its newest photo was taken: the first that is added.
        private(set) var newest: Date?
        var all = Tally()
        var center = Center()
        /// In earlier years, at this time of the year.
        var aroundToday = Tally()
        /// In the last weeks.
        var lately = Tally()

        mutating func add(_ asset: Asset, taken: Date, favorite: Bool, isAroundToday: Bool, isLate: Bool) {
            if newest == nil { newest = taken }
            all.add(asset, favorite: favorite)
            center.add(asset)
            if isAroundToday { aroundToday.add(asset, favorite: favorite) }
            if isLate { lately.add(asset, favorite: favorite) }
        }
    }

    private struct Library {
        var cities: [String: City] = [:]
        var christmas = Tally()
    }

    private static func read(_ input: Input, today: Date) -> Library {
        var library = Library()
        let day = dayFromMarch(today)
        let recent = today.addingTimeInterval(-recentDays * 86_400)
        // This time of the year, but not this time.
        let earlier = today.addingTimeInterval(-180 * 86_400)
        for asset in input.assets where !asset.isTrashed && !input.removed.contains(asset.id) {
            let favorite = input.favorites[asset.id] ?? asset.isFavorite
            let local = asset.localDate
            let taken = dayFromMarch(local)
            if christmasDays.contains(taken) { library.christmas.add(asset, favorite: favorite) }
            // The parser doesn't know a city of one or two letters.
            guard let name = asset.city, name.count > 2 else { continue }
            let apart = abs(taken - day)
            // In place: a copy for every photo takes long.
            library.cities[name, default: City()].add(
                asset, taken: local, favorite: favorite,
                isAroundToday: local < earlier && min(apart, 366 - apart) <= aroundDays, isLate: local > recent)
        }
        return library
    }

    /// By number of photos. One that is searched for often comes first.
    private static func places(
        _ library: Library, without homeCity: String?, often: [SearchHabit], amount: Amount
    ) -> [SearchBubble] {
        let ranked = library.cities.filter { $0.key != homeCity }
            .sorted { ($1.value.all.count, $0.key) < ($0.value.all.count, $1.key) }.map(\.key)
        let first = often.lazy.compactMap { habit in
            if case .city(let name) = habit.term { ranked.first { $0 == name } } else { nil }
        }.first
        return ([first].compactMap(\.self) + ranked.filter { $0 != first }).prefix(
            amount == .pad ? amount.limit : placeSizes.count
        ).enumerated().map {
            bubble(
                $1, photo: library.cities[$1]?.all.best.bubblePhoto,
                size: placeSizes.indices.contains($0) ? placeSizes[$0] : 88)
        }
    }

    private static func nearest(_ home: GeoPoint, among cities: [String: Center]) -> String? {
        let distances = cities.compactMap { name, center -> (name: String, distance: Double)? in
            center.point.map { (name, $0.distanceKm(to: home)) }
        }
        return distances.min(by: { ($0.distance, $0.name) < ($1.distance, $1.name) })?.name
    }

    // MARK: Of the day

    /// The day of a year that begins on March 1, from 0, without the calendar: it is asked for every photo.
    private static func dayFromMarch(_ local: Date) -> Int {
        // Days since March 1 of year 0, then the Gregorian calendar by hand.
        let day = Int((local.timeIntervalSince1970 / 86_400).rounded(.down)) + 719_468
        let dayOfEra = ((day % 146_097) + 146_097) % 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        return dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    }

    /// December 20 to 31, as `QueryParser` reads "christmas", counted from March 1.
    private static let christmasDays = 294...305

    /// From five days before until the end of the year.
    private static func christmas(_ library: Library, today: Date) -> SearchBubble? {
        guard (christmasDays.lowerBound - 5...christmasDays.upperBound).contains(dayFromMarch(today)),
            let photo = library.christmas.best.bubblePhoto
        else { return nil }
        return SearchBubble(kind: .season, label: "Christmas", words: "christmas", photo: photo, size: todaySize)
    }

    /// The city that most photos of these days in earlier years are from.
    private static func thisTimeOfYear(
        _ library: Library, without named: Set<String>, isAway: (City) -> Bool
    ) -> SearchBubble? {
        library.cities.filter { $0.value.aroundToday.count >= fewPhotos && !named.contains($0.key) && isAway($0.value) }
            .min { ($1.value.aroundToday.count, $0.key) < ($0.value.aroundToday.count, $1.key) }
            .map { bubble($0.key, photo: $0.value.aroundToday.best.bubblePhoto, size: todaySize) }
    }

    /// The city away from home with the newest photos.
    private static func recentTrip(
        _ library: Library, without named: Set<String>, isAway: (City) -> Bool
    ) -> SearchBubble? {
        library.cities.filter { $0.value.lately.count >= fewPhotos && !named.contains($0.key) && isAway($0.value) }
            .min { ($1.value.newest ?? .distantPast, $0.key) < ($0.value.newest ?? .distantPast, $1.key) }
            .map { bubble($0.key, photo: $0.value.lately.best.bubblePhoto, size: tripSize) }
    }

    /// Someone or somewhere not looked at for long: another one every day, a person one day and a place the next.
    private static func surprises(
        _ input: Input, _ library: Library, today: Date, day: Int, without named: Set<String>, people: [SearchBubble],
        places: [SearchBubble]
    ) -> [SearchBubble] {
        let shown = Set(people.prefix(personSizes.count).map(\.id))
        let someone = input.people.filter { person in
            !person.name.isEmpty && person.assetCount >= manyPhotos && !input.recentPeople.contains(person.id)
                && !input.habits.recent.contains(.person(id: person.id))
        }
        .map { bubble($0, size: surpriseSize) }.filter { !shown.contains($0.id) }
        let yearAgo = today.addingTimeInterval(-365 * 86_400)
        let somewhere = library.cities.filter { name, city in
            city.all.count >= manyPhotos && (city.newest ?? .distantPast) < yearAgo && !named.contains(name)
                && !input.habits.recent.contains(.city(name))
        }
        .map { bubble($0.key, photo: $0.value.all.best.bubblePhoto, size: surpriseSize) }

        func pick(_ list: [SearchBubble]) -> SearchBubble? {
            let id = DailyPick.from(list.map(\.id), day: day)
            return list.first { $0.id == id }
        }
        let isPersonsDay = LocalClock.daysBetween(20_000_101, day) % 2 == 0
        let first = isPersonsDay ? pick(someone) ?? pick(somewhere) : pick(somewhere) ?? pick(someone)
        guard let first else { return [] }
        guard input.amount == .pad else { return [first] }
        // The second surprise follows the extra people and cities, so skip those too.
        let other: SearchBubble?
        if first.kind == .city {
            let reserved = Set(people.prefix(6).map(\.id))
            other = pick(someone.filter { !reserved.contains($0.id) })
        } else {
            let reserved = Set(places.filter { !named.contains($0.label) }.prefix(2).map(\.id))
            other = pick(somewhere.filter { !reserved.contains($0.id) })
        }
        return [first, other].compactMap(\.self)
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

    // MARK: Looks

    /// The day's looks. A word that is searched for often takes the place of one.
    private static func looks(_ input: Input) -> [SearchBubble] {
        var found = looks.compactMap { look in input.looks[look].map { (word: look, photos: $0) } }
        let often = input.habits.often.lazy.compactMap { habit -> (word: String, photos: [SearchBubble.Photo])? in
            guard case .word(let word) = habit.term, let photo = habit.photo, !input.removed.contains(photo.id) else {
                return nil
            }
            return (word, [photo])
        }.first
        if let often { found = [often] + found.filter { $0.word != often.word } }

        var used = Set<String>()
        var out: [SearchBubble] = []
        for look in found where out.count < input.amount.looksPerDay {
            // Two looks that found the same photo show different ones where they can.
            let kept = look.photos.filter { !input.removed.contains($0.id) }
            guard let photo = kept.first(where: { !used.contains($0.id) }) ?? kept.first else { continue }
            used.insert(photo.id)
            out.append(
                SearchBubble(
                    kind: .look, label: look.word.capitalized, words: look.word, photo: photo,
                    size: lookSizes[out.count]))
        }
        return out
    }
}

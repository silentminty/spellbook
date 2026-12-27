import CoreGraphics
import Foundation

/// A spell that fits a photo: a short line about this photo, and where its page opens.
nonisolated struct PhotoSpell: Identifiable, Hashable, Sendable {
    /// What the page needs to open at the photo. The router turns it into pages (`routes`).
    enum Opening: Hashable, Sendable {
        case wideWorld(assetID: String)
        case livePortrait(assetID: String)
        case trip(UUID)
        /// The person's year page, at the photo's month (1 to 12).
        case person(id: String, year: Int, month: Int)
        /// The date in this year, at the photo's own year.
        case date(dayKey: Int, year: Int, assetID: String)
        case atlas(AtlasSpot)
        case byHeart(assetID: String)
        case palette(year: Int)
    }

    let spell: SpellID
    let line: String
    let opening: Opening

    var id: SpellID { spell }
}

/// Which spells a photo belongs to. Spec: `docs/photo-page.md`, "Which spells, and where they open".
///
/// Each spell's own rule decides what fits. Everything about the library is looked up in `Known`, so asking for one photo
/// takes no search. Hidden spells count: hiding is about Home.
nonisolated enum PhotoSpells {
    static let limit = 5

    struct Person: Hashable, Sendable {
        let id: String
        let name: String
    }

    /// What the whole library says about dates and Live Photos.
    struct Dates: Equatable, Sendable {
        /// The days with photos (yyyymmdd), by month and day (mmdd).
        fileprivate private(set) var days: [Int: [Int]] = [:]
        fileprivate private(set) var years: Set<Int> = []
        fileprivate private(set) var portraits: Set<String> = []

        init() {}

        init(_ assets: [Asset], removed: Set<String> = []) {
            for day in LibraryOrder.days(assets) {
                var isEmpty = true
                for asset in day.assets where !asset.isTrashed && !removed.contains(asset.id) {
                    isEmpty = false
                    if Spells.isLivePortrait(asset) { portraits.insert(asset.id) }
                }
                guard !isEmpty else { continue }
                days[day.key % 10_000, default: []].append(day.key)
                years.insert(day.key / 10_000)
            }
        }
    }

    /// Which saved trip holds a photo. When several do, it's the shortest one.
    struct Trips: Equatable, Sendable {
        struct Trip: Equatable, Sendable {
            let id: UUID
            let line: String
        }

        private var trips: [Trip] = []
        private var tripOfPhoto: [String: Int] = [:]

        init() {}

        init(_ saved: [SavedTrip], library: TripSuggestions.Library, states: PlaceStates.Table = [:]) {
            for trip in saved.sorted(by: { $0.days != $1.days ? $0.days < $1.days : SavedTrip.precedes($0, $1) }) {
                let photos = TripStory.photos(of: trip, library: library)
                var places: Set<String> = []
                for photo in photos {
                    places.formUnion(
                        [photo.city, photo.country, TripCity(photo).flatMap { states[$0] }].compactMap(\.self))
                    if tripOfPhoto[photo.id] == nil { tripOfPhoto[photo.id] = trips.count }
                }
                trips.append(
                    Trip(id: trip.id, line: PhotoSpells.tripLine(name: trip.name, days: trip.days, places: places)))
            }
        }

        func trip(of assetID: String) -> Trip? { tripOfPhoto[assetID].map { trips[$0] } }
    }

    /// What the device knows about the whole library, ready to look a photo up in.
    struct Known: Sendable {
        var dates = Dates()
        var trips = Trips()
        /// The photos Wide world has a place for.
        var wideWorld: Set<String> = []
        /// Nil until Atlas has its lights.
        var atlas: Atlas.Library?
        var favorites = ByHeart.Library(assets: [])
        /// Photos deleted in the app, which the rest may still have for a moment.
        var removed: Set<String> = []
    }

    /// At most five spells, the rarer ones first. `people` come from `people(listed:faces:)`, `origin` is the spell the
    /// photo was opened from, and `today` is a wall-clock date (see `LocalClock`).
    static func spells(
        for photo: Asset, people: [Person] = [], known: Known, today: Date,
        from origin: SpellID? = nil
    ) -> [PhotoSpell] {
        guard !photo.isTrashed, !known.removed.contains(photo.id) else { return [] }
        let day = LocalClock.dayKey(photo.localDate)
        let year = day / 10_000
        var spells: [PhotoSpell] = []

        func add(_ spell: SpellID, _ line: String, _ opening: PhotoSpell.Opening) {
            guard spell != origin, !SpellID.shelved.contains(spell) else { return }
            spells.append(PhotoSpell(spell: spell, line: line, opening: opening))
        }

        if known.wideWorld.contains(photo.id) {
            add(.wideWorld, "Look around", .wideWorld(assetID: photo.id))
        }
        if known.dates.portraits.contains(photo.id) {
            let name = people.first.map { SpellSubtitle.firstName($0.name) } ?? "it"
            add(.livePortraits, "See \(name) move", .livePortrait(assetID: photo.id))
        }
        if let trip = known.trips.trip(of: photo.id) {
            add(.lastTrip, trip.line, .trip(trip.id))
        }
        if let first = people.first {
            add(.peopleOverTime, peopleLine(people), .person(id: first.id, year: year, month: day / 100 % 100))
        }
        let date = Spells.YearsAgoTodayDay(photoDay: day, today: today)
        let others = otherYears(than: year, on: date, in: known.dates)
        if date.matches(day), others > 0 {
            add(
                .yearsAgoToday, "\(others) other \(others == 1 ? "year" : "years")",
                .date(dayKey: date.key, year: year, assetID: photo.id)
            )
        }
        if let located = known.atlas?.asset(photo.id), let point = Atlas.location(of: located) {
            add(
                .passport, placeLine(located),
                .atlas(AtlasSpot(assetID: photo.id, place: point, hasTown: Atlas.Place(located).city != nil)))
        }
        if known.favorites.contains(photo.id) {
            add(.silver, SpellSubtitle.favorites(known.favorites.count), .byHeart(assetID: photo.id))
        }
        if year <= LocalClock.year(today), known.dates.years.contains(year) {
            add(.colorOfYear, "Your \(year)", .palette(year: year))
        }
        return Array(spells.prefix(limit))
    }

    private static func otherYears(than year: Int, on date: Spells.YearsAgoTodayDay, in dates: Dates) -> Int {
        var years: Set<Int> = []
        for monthDay in date.monthDays {
            for day in dates.days[monthDay] ?? [] where date.matches(day) { years.insert(day / 10_000) }
        }
        return years.subtracting([year]).count
    }

    // MARK: People

    /// The people with a name who aren't hidden, the largest face first. Without face positions they keep their order, so
    /// the answer doesn't change by chance. `listed` comes with the photo's details, and `faces` a moment later.
    static func people(listed: [PersonDTO], faces: [FaceDTO]) -> [Person] {
        let everyone = listed + faces.compactMap(\.person)
        var skipped = Set(everyone.filter { $0.isHidden == true }.map(\.id))
        var people: [Person] = []
        for person in everyone {
            let name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, skipped.insert(person.id).inserted else { continue }
            people.append(Person(id: person.id, name: name))
        }
        var sizes: [String: CGFloat] = [:]
        for face in faces {
            guard let id = face.person?.id else { continue }
            sizes[id] = max(sizes[id] ?? 0, face.unitRect.width * face.unitRect.height)
        }
        return people.enumerated().sorted {
            let (left, right) = (sizes[$0.element.id] ?? 0, sizes[$1.element.id] ?? 0)
            return left != right ? left > right : $0.offset < $1.offset
        }.map(\.element)
    }

    /// "Maya", "Maya & Leo", "Maya and 3 others".
    static func peopleLine(_ people: [Person]) -> String {
        let names = people.map { SpellSubtitle.firstName($0.name) }
        guard names.count > 2 else { return PeopleNames.joined(names) }
        return "\(names[0]) and \(names.count - 1) others"
    }

    // MARK: Places

    /// "5 days in Iceland" for a trip that is called after its `places`, as suggested trips are. Another name is the
    /// person's own and stands alone.
    static func tripLine(name: String, days: Int, places: Set<String>) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let length = "\(days) \(days == 1 ? "day" : "days")"
        // What a suggestion without any place names is called.
        guard !name.isEmpty, name != "Trip" else { return length }
        let parts = places.contains(name) ? [name] : name.components(separatedBy: " & ")
        guard parts.allSatisfy(places.contains) else { return name }
        return "\(length) in \(parts.map(inSentence).joined(separator: " & "))"
    }

    private static let unitedStates: Set<String> = ["United States of America", "United States"]
    private static let withArticle: Set<String> = [
        "Bahamas", "Czech Republic", "Dominican Republic", "Maldives", "Netherlands", "Philippines",
        "United Arab Emirates",
        "United Kingdom",
    ]

    private static func inSentence(_ place: String) -> String {
        if unitedStates.contains(place) { return "the US" }
        return withArticle.contains(place) ? "the \(place)" : place
    }

    /// The town, or else the country. Atlas says "somewhere" when the server knows neither.
    private static func placeLine(_ photo: Asset) -> String {
        let place = Atlas.Place(photo)
        if let city = place.city { return city }
        guard let country = place.country else { return "Somewhere" }
        return unitedStates.contains(country) ? "United States" : country
    }
}

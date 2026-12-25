import CoreGraphics
import Foundation
import Testing
@testable import immich_native

nonisolated private let today = LocalClock.date(year: 2026, month: 12, day: 25)

nonisolated private func photo(
    _ id: String, _ day: Int = 20240310, live: Bool = false, video: Bool = false, favorite: Bool = false,
    trashed: Bool = false, at point: GeoPoint? = nil, city: String? = nil, country: String? = nil
) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.dateFromDayKey(day).addingTimeInterval(12 * 3600), localOffsetHours: 0,
        isImage: !video, ratio: 1, livePhotoVideoId: live ? "\(id)-motion" : nil, isFavorite: favorite,
        isTrashed: trashed,
        city: city, country: country, latitude: point?.lat, longitude: point?.lon)
}

nonisolated private func person(_ id: String, _ name: String, hidden: Bool? = false) -> PersonDTO {
    PersonDTO(id: id, name: name, isHidden: hidden)
}

/// A face as a square of `side` hundredths of the photo.
nonisolated private func face(_ person: PersonDTO?, side: Int) -> FaceDTO {
    FaceDTO(
        id: UUID().uuidString, boundingBoxX1: 0, boundingBoxX2: side, boundingBoxY1: 0, boundingBoxY2: side,
        imageWidth: 100, imageHeight: 100, person: person)
}

/// Everything the device knows about `library`.
nonisolated private func known(
    _ library: [Asset], trips: [SavedTrip] = [], wideWorld: Set<String> = [], removed: Set<String> = [],
    favorites: [String: Bool] = [:]
) async throws -> PhotoSpells.Known {
    let shown = LibraryOrder.applying(removed: removed, favorites: favorites, to: library)
    return PhotoSpells.Known(
        dates: .init(library, removed: removed),
        trips: .init(trips, library: await TripSuggestions.prepare(shown)),
        wideWorld: wideWorld,
        atlas: try Atlas.Library(assets: library, removed: removed, favorites: favorites),
        favorites: ByHeart.Library(assets: library, removed: removed, favorites: favorites),
        removed: removed
    )
}

nonisolated private func spells(
    _ photo: Asset, people: [PhotoSpells.Person] = [], _ known: PhotoSpells.Known, today: Date = today,
    from: SpellID? = nil
) -> [PhotoSpell] {
    PhotoSpells.spells(for: photo, people: people, known: known, today: today, from: from)
}

struct PhotoSpellsTests {
    private let maya = PhotoSpells.Person(id: "maya", name: "Maya Lind")
    private let reykjavik = GeoPoint(lat: 64.1, lon: -21.9)

    /// A photo that every spell fits, among others.
    private func everything() async throws -> (Asset, PhotoSpells.Known) {
        let all = photo("all", live: true, favorite: true, at: reykjavik, city: "Reykjavik", country: "Iceland")
        let trip = SavedTrip(name: "Iceland", startDay: 20240308, endDay: 20240312)
        return (all, try await known([all, photo("before", 20200310)], trips: [trip], wideWorld: ["all"]))
    }

    // MARK: Order and limit

    @Test func theRarestFiveComeInTheOrderOfTheTable() async throws {
        let (all, known) = try await everything()
        let found = spells(all, people: [maya], known)
        #expect(found.map(\.spell) == [.wideWorld, .livePortraits, .lastTrip, .peopleOverTime, .yearsAgoToday])
        #expect(found.map(\.line) == ["Look around", "See Maya move", "5 days in Iceland", "Maya", "1 other year"])
    }

    @Test func theSpellItCameFromMakesRoomForTheNext() async throws {
        let (all, known) = try await everything()
        #expect(
            spells(all, people: [maya], known, from: .wideWorld).map(\.spell)
                == [.livePortraits, .lastTrip, .peopleOverTime, .yearsAgoToday, .passport])
        for origin in [SpellID.wideWorld, .livePortraits, .lastTrip, .peopleOverTime, .yearsAgoToday] {
            #expect(!spells(all, people: [maya], known, from: origin).map(\.spell).contains(origin))
        }
    }

    @Test func theLastThreeFollowInOrder() async throws {
        let shot = photo("a", favorite: true, at: reykjavik, city: "Reykjavik", country: "Iceland")
        let found = spells(shot, try await known([shot]))
        #expect(found.map(\.spell) == [.passport, .silver, .colorOfYear])
        #expect(found.map(\.line) == ["Reykjavik", "1 favorite", "Your 2024"])
        #expect(
            found.map(\.opening) == [
                .atlas(AtlasSpot(assetID: "a", place: reykjavik, hasTown: true)), .byHeart(assetID: "a"),
                .palette(year: 2024),
            ])
    }

    @Test func spellsPutAwayNeverShow() async throws {
        let (all, known) = try await everything()
        let shown = Set(spells(all, people: [maya], known).map(\.spell))
        #expect(shown.isDisjoint(with: SpellID.shelved))
    }

    // MARK: Row by row

    @Test func wideWorldFitsOnlyItsOwnPlaces() async throws {
        let place = photo("place"), other = photo("other")
        let known = try await known([place, other], wideWorld: ["place"])
        #expect(
            spells(place, known).first
                == PhotoSpell(spell: .wideWorld, line: "Look around", opening: .wideWorld(assetID: "place")))
        #expect(!spells(other, known).map(\.spell).contains(.wideWorld))
    }

    @Test func livePortraitsNamesThePersonOnceTheNameIsThere() async throws {
        let live = photo("live", live: true), still = photo("still"), video = photo("video", video: true)
        let known = try await known([live, still, video])
        #expect(
            spells(live, known).first
                == PhotoSpell(spell: .livePortraits, line: "See it move", opening: .livePortrait(assetID: "live")))
        #expect(spells(live, people: [maya], known).first?.line == "See Maya move")
        #expect(!spells(still, known).map(\.spell).contains(.livePortraits))
        #expect(!spells(video, known).map(\.spell).contains(.livePortraits))
    }

    @Test func tripsFollowsTheSavedTripAndWhatWasLeftOutOrAdded() async throws {
        let inside = photo("in", 20240309, at: reykjavik, country: "Iceland"), left = photo("left", 20240310)
        let added = photo("added", 20240315), after = photo("after", 20240316)
        let trip = SavedTrip(
            name: "Iceland", startDay: 20240308, endDay: 20240312,
            addedAssetIDs: ["added"], removedAssetIDs: ["left"])
        let known = try await known([inside, left, added, after], trips: [trip])
        func fits(_ photo: Asset) -> PhotoSpell? { spells(photo, known).first { $0.spell == .lastTrip } }
        #expect(fits(inside) == PhotoSpell(spell: .lastTrip, line: "5 days in Iceland", opening: .trip(trip.id)))
        #expect(fits(added) != nil && fits(left) == nil && fits(after) == nil)
    }

    @Test func aTripHoldsTheSamePhotosAsItsPage() async {
        let shots = (0..<12).map { index in
            photo("p\(index)", 20240301 + index, at: index.isMultiple(of: 3) ? nil : reykjavik, country: "Iceland")
        }
        let library = await TripSuggestions.prepare(shots)
        for unplaced in [true, false] {
            let trip = SavedTrip(
                name: "Iceland", startDay: 20240302, endDay: 20240309, includesUnplaced: unplaced,
                addedAssetIDs: ["p10"], removedAssetIDs: ["p4"])
            let page = await TripStory.build(trip, library: library)
            #expect(Set(TripStory.photos(of: trip, library: library).map(\.id)) == Set(page.assets.map(\.id)))
        }
    }

    @Test func theShortestTripWinsWhenTwoHoldThePhoto() async throws {
        let shot = photo("a", 20240309, at: reykjavik, city: "Vík", country: "Iceland")
        let long = SavedTrip(name: "Iceland", startDay: 20240301, endDay: 20240320)
        let short = SavedTrip(name: "Vík", startDay: 20240309, endDay: 20240309)
        let found = spells(shot, try await known([shot], trips: [long, short]))
        #expect(found.first?.line == "1 day in Vík" && found.first?.opening == .trip(short.id))
    }

    @Test func aTripsOwnNameWinsOverItsPlace() {
        func line(_ name: String, days: Int = 5) -> String {
            PhotoSpells.tripLine(
                name: name, days: days, places: ["Iceland", "Vík", "Trinidad & Tobago", "United States"])
        }
        #expect(line("Iceland") == "5 days in Iceland")
        #expect(line("Iceland & Vík") == "5 days in Iceland & Vík")
        #expect(line("Trinidad & Tobago") == "5 days in Trinidad & Tobago")
        #expect(line("United States") == "5 days in the US")
        #expect(line("Our honeymoon") == "Our honeymoon")
        #expect(line("Trip", days: 1) == "1 day" && line(" ") == "5 days")
    }

    @Test func peopleOverTimeOpensTheFirstPersonAtThePhotosMonth() async throws {
        let shot = photo("a", 20240310)
        let known = try await known([shot])
        #expect(
            spells(shot, people: [maya], known).first
                == PhotoSpell(spell: .peopleOverTime, line: "Maya", opening: .person(id: "maya", year: 2024, month: 3)))
        // Names arrive later than the photo: nobody yet, then a new answer.
        #expect(!spells(shot, known).map(\.spell).contains(.peopleOverTime))
    }

    @Test func thePeopleLineHasUpToTwoNames() {
        let people = ["Maya Lind", "Leo", "Sam", "Ana"].map { PhotoSpells.Person(id: $0, name: $0) }
        #expect(PhotoSpells.peopleLine(Array(people.prefix(1))) == "Maya")
        #expect(PhotoSpells.peopleLine(Array(people.prefix(2))) == "Maya & Leo")
        #expect(PhotoSpells.peopleLine(Array(people.prefix(3))) == "Maya and 2 others")
        #expect(PhotoSpells.peopleLine(people) == "Maya and 3 others")
    }

    @Test func theLargestFaceComesFirstAndOnlyNamedPeopleCount() {
        let maya = person("maya", "Maya"), leo = person("leo", "Leo", hidden: nil)
        let hidden = person("ana", "Ana", hidden: true), unnamed = person("x", " ")
        #expect(PhotoSpells.people(listed: [unnamed, maya, hidden, leo], faces: []).map(\.id) == ["maya", "leo"])
        let faces = [
            face(maya, side: 10), face(hidden, side: 90), face(leo, side: 30), face(nil, side: 80),
            face(maya, side: 12),
        ]
        #expect(PhotoSpells.people(listed: [maya, leo], faces: faces).map(\.id) == ["leo", "maya"])
        #expect(PhotoSpells.people(listed: [], faces: faces).map(\.id) == ["leo", "maya"])
        // Hidden in either list counts.
        #expect(PhotoSpells.people(listed: [person("ana", "Ana", hidden: nil)], faces: [face(hidden, side: 9)]).isEmpty)
        // Equal faces keep the order of the list.
        let equal = [face(leo, side: 10), face(maya, side: 10)]
        #expect(PhotoSpells.people(listed: [maya, leo], faces: equal).map(\.id) == ["maya", "leo"])
    }

    @Test func yearsAgoTodayCountsTheOtherYearsOfTheDate() async throws {
        let shots = [
            photo("a", 20240310), photo("b", 20240310), photo("c", 20210310), photo("d", 20190310),
            photo("e", 20260310), photo("f", 20230311),
        ]
        let known = try await known(shots)
        func fits(_ photo: Asset) -> PhotoSpell? { spells(photo, known).first { $0.spell == .yearsAgoToday } }
        #expect(
            fits(shots[0])
                == PhotoSpell(
                    spell: .yearsAgoToday, line: "3 other years",
                    opening: .date(dayKey: 20260310, year: 2024, assetID: "a")))
        // Also for a photo from this year. A date with photos in one year only has nothing to go to.
        #expect(fits(shots[4])?.opening == .date(dayKey: 20260310, year: 2026, assetID: "e"))
        #expect(fits(shots[5]) == nil)
    }

    @Test func aPhotoFromFebruary29ComesBackOnThe28thUnlessThisYearHasA29th() async throws {
        let leap = photo("leap", 20240229), plain = photo("plain", 20230228)
        let known = try await known([leap, plain, photo("older", 20200229)])
        func fits(_ photo: Asset, in year: Int) -> PhotoSpell? {
            spells(photo, known, today: LocalClock.date(year: year, month: 12, day: 25)).first {
                $0.spell == .yearsAgoToday
            }
        }
        #expect(fits(leap, in: 2026)?.opening == .date(dayKey: 20260228, year: 2024, assetID: "leap"))
        #expect(fits(leap, in: 2026)?.line == "2 other years")
        #expect(fits(leap, in: 2028)?.opening == .date(dayKey: 20280229, year: 2024, assetID: "leap"))
        #expect(fits(leap, in: 2028)?.line == "1 other year")
        #expect(fits(plain, in: 2028) == nil)
    }

    @Test(arguments: [20240310, 20260310, 20240229, 20230228])
    func thePageOfTheDateShowsThePhotoAndTheYearsOfTheLine(_ day: Int) async throws {
        let shots = [20190310, 20240310, 20260310, 20200229, 20230228, 20240229].map { photo("\($0)", $0) }
        let shot = photo("\(day)", day)
        let spell = try #require(spells(shot, try await known(shots)).first { $0.spell == .yearsAgoToday })
        guard case .date(let key, let year, _) = spell.opening else { return #expect(Bool(false)) }
        let page = Spells.yearsAgoTodayPage(shots, today: LocalClock.dateFromDayKey(key), withThisYear: true)
        #expect(page.sections.first { $0.year == year }?.assets.contains(shot) == true)
        #expect(spell.line.hasPrefix("\(page.sections.count - 1) other"))
    }

    @Test func thePageOfTodayStillLeavesThisYearOut() {
        let shots = [photo("now", 20261225), photo("then", 20251225)]
        #expect(Spells.yearsAgoTodayPage(shots, today: today).sections.map(\.subtitle) == ["Last year"])
        #expect(
            Spells.yearsAgoTodayPage(shots, today: today, withThisYear: true).sections.map(\.subtitle) == [
                "This year", "Last year",
            ])
    }

    @Test func atlasNamesTheTownOrElseTheCountry() async throws {
        let shots = [
            photo("town", at: reykjavik, city: "Reykjavik", country: "Iceland"),
            photo("country", at: reykjavik, country: "Iceland"),
            photo("us", at: reykjavik, country: "United States of America"), photo("sea", at: reykjavik),
            photo("nowhere", city: "Reykjavik"),
        ]
        let known = try await known(shots)
        let lines = shots.map { shot in spells(shot, known).first { $0.spell == .passport }?.line }
        #expect(lines == ["Reykjavik", "Iceland", "United States", "Somewhere", nil])
    }

    @Test func aHeartCountsAtOnceAndSoDoesTakingItAway() async throws {
        let shots = [photo("a"), photo("b", favorite: true), photo("c", favorite: true)]
        let known = try await known(shots, favorites: ["a": true, "b": false])
        #expect(spells(shots[0], known).first { $0.spell == .silver }?.line == "2 favorites")
        #expect(!spells(shots[1], known).map(\.spell).contains(.silver))
    }

    @Test func paletteTakesVideosAndPhotosUpToThisYear() async throws {
        let video = photo("video", 20250601, video: true), future = photo("future", 20270601)
        let known = try await known([video, future])
        #expect(
            spells(video, known) == [PhotoSpell(spell: .colorOfYear, line: "Your 2025", opening: .palette(year: 2025))])
        #expect(spells(future, known).isEmpty)
    }

    // MARK: Gone or not there yet

    @Test func removedPhotosHaveNoSpellsAndDontCountForOthers() async throws {
        let shots = [
            photo("a", 20240310), photo("gone", 20210310, favorite: true), photo("trashed", 20200310, trashed: true),
        ]
        let known = try await known(shots, removed: ["gone"])
        #expect(spells(shots[0], known).map(\.spell) == [.colorOfYear])
        #expect(spells(shots[1], known).isEmpty && spells(shots[2], known).isEmpty)
    }

    @Test func nothingFitsUntilTheLibraryIsKnown() {
        #expect(spells(photo("a", live: true, favorite: true, at: reykjavik), PhotoSpells.Known()).isEmpty)
    }

    // MARK: Speed

    @Test func aHundredThousandPhotosArePreparedOnceAndAskingIsInstant() async throws {
        let places = [("Oslo", "Norway"), ("Rome", "Italy"), ("Lima", "Peru")]
        let start = LocalClock.date(year: 2006)
        var library: [Asset] = (0..<100_000).map { index in
            let place = places[index % 3]
            return Asset(
                id: "asset-\(index)", fileCreatedAt: start.addingTimeInterval(Double(index) * 6500),
                localOffsetHours: 0,
                isImage: true, ratio: 1, livePhotoVideoId: index.isMultiple(of: 2) ? "motion" : nil,
                isFavorite: index.isMultiple(of: 10), isTrashed: false, city: place.0, country: place.1,
                latitude: Double(index % 120) - 60, longitude: Double(index % 300) - 150)
        }
        library.sort(by: ByHeart.newestFirst)
        let trips = (0..<60).map { index in
            let first = LocalClock.date(year: 2007 + index / 4, month: 1 + index % 4 * 3, day: 3)
            return SavedTrip(
                name: "Norway", startDay: LocalClock.dayKey(first),
                endDay: LocalClock.dayKey(first.addingTimeInterval(9 * 86400)))
        }
        let clock = ContinuousClock()
        let began = clock.now
        let sorted = await TripSuggestions.prepare(library)
        let sortTime = clock.now - began
        var dates = PhotoSpells.Dates(), held = PhotoSpells.Trips()
        let datesTime = clock.measure { dates = .init(library) }
        let tripsTime = clock.measure { held = .init(trips, library: sorted) }
        let known = PhotoSpells.Known(
            dates: dates, trips: held, atlas: try Atlas.Library(assets: library),
            favorites: ByHeart.Library(assets: library))
        var count = 0
        let asking = clock.measure {
            for index in stride(from: 0, to: 100_000, by: 100) {
                count += spells(library[index], people: [maya], known).count
            }
        }
        print(
            "PhotoSpells, 100,000 photos: dates \(datesTime), library for trips \(sortTime), 60 trips \(tripsTime), one photo \(asking / 1000)"
        )
        #expect(count > 1000)
        #expect(datesTime < .seconds(3) && tripsTime < .seconds(3) && asking / 1000 < .milliseconds(2))
    }
}

@MainActor
struct PhotoSpellRouteTests {
    @Test func everySpellHasItsPages() {
        let trip = UUID(), place = GeoPoint(lat: 64, lon: -22)
        #expect(
            PhotoSpell.Opening.wideWorld(assetID: "a").routes == [
                .wideWorldPlaces(current: "a"), .wideWorld(assetID: "a"),
            ])
        #expect(PhotoSpell.Opening.livePortrait(assetID: "a").routes == [.livePortraits(assetId: "a")])
        #expect(PhotoSpell.Opening.trip(trip).routes == [.lastTrip(tripID: trip)])
        #expect(
            PhotoSpell.Opening.person(id: "p", year: 2024, month: 3).routes == [
                .personYear(personId: "p", year: 2024, month: 3)
            ])
        #expect(
            PhotoSpell.Opening.date(dayKey: 20260310, year: 2024, assetID: "a").routes
                == [.yearsAgoToday(dayKey: 20260310, initialYear: 2024, withThisYear: true, photoID: "a")])
        let spot = AtlasSpot(assetID: "a", place: place, hasTown: true)
        #expect(PhotoSpell.Opening.atlas(spot).routes == [.atlasAt(spot)])
        #expect(PhotoSpell.Opening.byHeart(assetID: "a").routes == [.byHeart(opening: .photo("a"))])
        #expect(PhotoSpell.Opening.palette(year: 2024).routes == [.palette(year: 2024)])
    }

    @Test func aPhotoPageKnowsTheSpellItWasOpenedFrom() {
        let router = Router(), shot = photo("a")
        func origin() -> SpellID? {
            router.openViewer([shot], at: 0)
            return router.viewer?.spell
        }
        #expect(origin() == nil)
        router.push(.byHeart())
        #expect(origin() == .silver)
        router.push(.allPhotos)
        #expect(origin() == nil)
        router.go(.people)
        #expect(origin() == .peopleOverTime)
        router.push(.lastTrip(tripID: nil))
        #expect(origin() == .lastTrip)
    }

    @Test func atlasAtAPlaceIsAtlasInAnyStack() {
        let router = Router()
        let spot = AtlasSpot(assetID: "a", place: GeoPoint(lat: 64, lon: -22), hasTown: true)
        router.go(.people)
        router.push(.atlasAt(spot))
        #expect(router.showsAtlas && router.atlasTilePlace == nil)
        #expect(router.atlasIsOnTop(in: .people, isSectionRoot: false, inSearchStack: false))
        #expect(Route.atlasAt(spot).backTarget == Route.atlas.backTarget)
        router.pop(in: .people)
        #expect(!router.showsAtlas)
    }
}

@MainActor
struct PhotoSpellStoreTests {
    private struct TimedOut: Error {}

    private func until(_ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < limit else { throw TimedOut() }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    @Test func itPreparesOnlyForAPhotoPageAndFollowsTheTrips() async throws {
        let server = URL(string: "http://\(UUID().uuidString).test")!, suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appending(path: suite)
        let cache = BucketDiskCache(server: server, name: "main")
        let client = ImmichClient(server: server, apiKey: "test")
        let shot = photo("a", 20240310), older = photo("b", 20210310)
        let source = TimelineRefreshTests.Server(["2024-03-01": [shot], "2021-03-01": [older]])
        let timeline = TimelineStore(source: source, cache: cache, retryDelays: [])
        let library = LibraryIndex(timeline: timeline, client: client, defaults: defaults)
        let trips = TripStore(server: server, directory: directory, defaults: defaults)
        trips.load(userID: "someone")
        let byHeart = ByHeartStore(server: server, pipeline: ImagePipeline(client: client), defaults: defaults, seed: 1)
        let store = PhotoSpellStore(
            library: library,
            actions: AssetActions(
                client: client, timeline: timeline, trash: TimelineStore(client: client, trashed: true)),
            trips: trips, placeStates: PlaceStates(file: directory.appending(path: "states.json")) { _ in nil },
            byHeart: byHeart, atlas: AtlasStore(server: server, defaults: defaults),
            wideWorld: WideWorldStore(server: server, defaults: defaults))
        store.libraryForTrips = { await TripSuggestions.prepare(library.assets) }
        defer {
            library.cancel()
            byHeart.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: cache.dir)
        }
        func found() -> [SpellID] { store.spells(for: shot, today: today).map(\.spell) }

        library.ensureLoaded()
        try await until { library.state == .ready }
        #expect(found().isEmpty)

        let page = Task { await store.pageIsOpen() }
        try await until { found() == [.yearsAgoToday, .colorOfYear] }
        var trip = SavedTrip(name: "Porto", startDay: 20240309, endDay: 20240311)
        try trips.add(trip)
        try await until { found() == [.lastTrip, .yearsAgoToday, .colorOfYear] }
        trip.leaveOut(shot)
        try trips.update(trip)
        try await until { found() == [.yearsAgoToday, .colorOfYear] }
        // A heart shows as soon as By heart has it.
        await byHeart.updateLibrary(library.assets, favorites: ["a": true]).value
        #expect(found() == [.yearsAgoToday, .silver, .colorOfYear])

        page.cancel()
        await page.value
    }

    @Test func tripsArePreparedAgainOnlyForTheLibraryTheTripsAndAPhotoThatCameBack() {
        let porto = SavedTrip(name: "Porto", startDay: 20240309, endDay: 20240311)
        func source(_ revision: Int = 1, removed: Set<String> = [], trips: [SavedTrip]? = nil) -> PhotoSpellStore.Source
        {
            .init(photos: .init(revision: revision, removed: removed), trips: trips ?? [porto])
        }
        #expect(source().tripsHold(for: source(removed: ["a"])))
        #expect(source(removed: ["a"]).tripsHold(for: source(removed: ["a", "b"])))
        // They were made without "a", which was brought back.
        #expect(!source(removed: ["a"]).tripsHold(for: source()))
        #expect(!source().tripsHold(for: source(2)))
        #expect(!source().tripsHold(for: source(trips: [])))
    }
}

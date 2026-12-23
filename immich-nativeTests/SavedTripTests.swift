import Foundation
import Testing
@testable import immich_native

struct SavedTripRulesTests {
    private let first = LocalClock.date(year: 2024, month: 1, day: 1)

    private func shot(_ id: String, _ day: Int, hour: Double = 12, lat: Double? = 40,
                      lon: Double? = -100, city: String? = "Town", country: String = "United States") -> Asset {
        Asset(id: id, fileCreatedAt: first.addingTimeInterval(Double(day) * 86400 + hour * 3600),
              localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false,
              city: lat == nil ? nil : city, country: lat == nil ? nil : country, latitude: lat, longitude: lon)
    }

    @Test func usualPlacesFollowTheYearsLivedThere() async {
        let old = (0..<7).map { shot("old-\($0)", $0 * 7) }
        let second = (0..<7).map { shot("second-\($0)", $0 * 8, lon: -90) }
        let vacations = (0..<8).map { shot("vacation-\($0)", $0 * 365, lon: -70) }
        let index = await TripSuggestions.prepare(old + second + vacations + [shot("years-later", 900)])
        #expect(index.usual == Set((old + second).map(\.id)))
    }

    @Test func stretchesBridgeFiveQuietDaysAndExcludeOverlaps() async {
        let photos = [shot("a", 0), shot("b", 6), shot("quiet", 2, lat: nil), shot("c", 13), shot("d", 14)]
        let index = await TripSuggestions.prepare(photos)
        let both = await TripSuggestions.suggestions(in: index)
        #expect(both.map(\.startDay) == [20240114, 20240101])
        #expect(both.map(\.count) == [2, 3])
        let saved = SavedTrip(name: "Visit", startDay: 20240107, endDay: 20240110)
        #expect(await TripSuggestions.suggestions(in: index, saved: [saved]).map(\.startDay) == [20240114])
    }

    @Test func limitsCountUnplacedPhotosAndCalendarDays() async {
        let unplaced = (0..<9).map { shot("u\($0)", 0, lat: nil) }
        for count in [8, 9] {
            let index = await TripSuggestions.prepare([shot("a", 0)] + unplaced.prefix(count))
            #expect(await TripSuggestions.suggestions(in: index).count == (count == 9 ? 1 : 0))
        }
        // New locations each week keep the long stretch away from usual places.
        for count in [60, 61] {
            let photos = (0..<count).map { shot("\($0)", $0, lon: Double($0)) }
            let index = await TripSuggestions.prepare(photos)
            #expect(await TripSuggestions.suggestions(in: index).count == (count == 60 ? 1 : 0))
        }
    }

    @Test func planeMomentsGateAndFriends() async throws {
        let photos = [shot("window", 0, hour: 7, lon: -96),
                      shot("gate1", 0, hour: 8, lon: -105), shot("gate2", 0, hour: 11, lon: -105),
                      shot("burst1", 0, hour: 12, lon: -111), shot("burst2", 0, hour: 12.05, lon: -112),
                      shot("unplaced", 0, lat: nil), shot("after", 1, lat: nil), shot("friend", 2, lat: nil)]
        let index = await TripSuggestions.prepare(photos)
        let plane: Set<String> = ["window", "burst1", "burst2"]
        #expect(index.planeCandidates == plane)
        #expect(TripSuggestions.planeIDs(in: [photos[0]], library: index).isEmpty)
        var trip = SavedTrip(name: "Layover", startDay: 20240101, endDay: 20240101, addedAssetIDs: ["friend"])
        let all = await TripStory.build(trip, library: index)
        #expect(all.route.count == 2 && all.parts.first?.assets.count == 2)
        #expect(all.days[0].cover.map { !plane.contains($0.id) } == true)
        #expect(all.assets.count == 7 && all.friends.map(\.id) == ["friend"])
        trip.includesPlane = false
        trip.includesUnplaced = false
        let some = await TripStory.build(trip, library: index)
        #expect(some.assets.map(\.id) == ["gate1", "gate2", "friend"])
    }

    @Test func usualPhotosOnlyDropAtBoundariesWhenThereIsAnotherPlace() async {
        let regular = (1...7).map { shot("regular-\($0)", -7 * $0) }
        let boundary = [shot("first", 0), shot("middle", 1), shot("last", 2)]
        let away = [shot("a", 0, hour: 16, lon: -90), shot("b", 2, hour: 8, lon: -90)]
        let trip = SavedTrip(name: "Visit", startDay: 20240101, endDay: 20240103)
        let mixed = await TripSuggestions.prepare(regular + boundary + away)
        #expect(await TripStory.build(trip, library: mixed).assets.map(\.id) == ["a", "middle", "b"])
        let local = await TripSuggestions.prepare(regular + boundary)
        #expect(await TripStory.build(trip, library: local).assets.map(\.id) == boundary.map(\.id))
    }

    @Test func alaskaLayoverAndThreeDaysInColorado() async throws {
        let stops = [("Anchorage", 61.22), ("Seward", 60.1), ("Talkeetna", 62.32), ("Denali", 63.73), ("Fairbanks", 64.84)]
        for extended in [false, true] {
            var photos = [shot("window", 0, hour: 6, lon: -96),
                          shot("gate", 0, hour: 7, lon: -105, city: "Denver"),
                          shot("later", 0, hour: 10, lon: -105, city: "Denver")]
            if extended {
                photos += [shot("b", 1, lon: -105, city: "Boulder"), shot("c", 2, lon: -105, city: "Fort Collins")]
            }
            for (i, stop) in stops.enumerated() {
                photos.append(shot(stop.0, i + (extended ? 3 : 1), lat: stop.1, lon: -149, city: stop.0))
            }
            var states: PlaceStates.Table = [:]
            for photo in photos {
                if let city = TripCity(photo) { states[city] = stops.contains { $0.0 == city.city } ? "Alaska" : "Colorado" }
            }
            let index = await TripSuggestions.prepare(photos)
            let suggestions = await TripSuggestions.suggestions(in: index, states: states)
            let suggestion = try #require(suggestions.first)
            #expect(suggestions.count == 1 && suggestion.name == (extended ? "Colorado & Alaska" : "Alaska"))
            #expect(suggestion.parts.map(\.onTheWay) == [!extended, false])
            let offline = await TripSuggestions.suggestions(in: index)
            #expect(offline.first?.name == "United States")
        }
    }

    @Test func friendsPhotosAreUnplacedFromTheWeekAfterAndNotInAnotherTrip() async {
        // Days 0–1 are the trip; `shot`'s day 0 is January 1, 2024.
        let library = await TripSuggestions.prepare([
            shot("during", 1, lat: nil), shot("first", 2, lat: nil), shot("placed", 2), shot("other's pick", 3, lat: nil),
            shot("other's day", 5, lat: nil), shot("last", 8, lat: nil), shot("late", 9, lat: nil), shot("later", 20, lat: nil),
        ])
        var trip = SavedTrip(name: "Trip", startDay: 20240101, endDay: 20240102)
        var other = SavedTrip(name: "Other", startDay: 20240106, endDay: 20240106, addedAssetIDs: ["other's pick"])
        func ids() async -> [[String]] {
            await TripStory.friendDays(for: trip, others: [trip, other], library: library).map { $0.assets.map(\.id) }
        }
        #expect(await ids() == [["first"], ["last"]])
        #expect(await TripStory.build(trip, library: library).friends.isEmpty)   // nothing is picked for you
        other.includesUnplaced = false
        #expect(await ids() == [["first"], ["other's day"], ["last"]])
        // An earlier pick stays in the list outside the week, so it can be taken out again.
        trip.addedAssetIDs = ["first", "later"]
        #expect(await ids() == [["first"], ["other's day"], ["last"], ["later"]])
        let story = await TripStory.build(trip, library: library)
        #expect(story.friends.map(\.id) == ["first", "later"] && story.days.count == 1 && story.photoCount == 3)
    }

    @Test func photosTakenOutLeaveTheDaysRouteAndCountsAndCanComeBack() async throws {
        let far = shot("far", 1, hour: 20, lon: -101)
        let friend = shot("friend", 3, lat: nil)
        let library = await TripSuggestions.prepare([shot("a", 0), shot("b", 1), far, shot("unplaced", 1, lat: nil), friend])
        var trip = SavedTrip(name: "Trip", startDay: 20240101, endDay: 20240102, addedAssetIDs: ["friend"])
        trip.leaveOut(far)
        trip.leaveOut(friend)
        #expect(trip.removedAssetIDs == ["far"] && trip.addedAssetIDs.isEmpty)   // a friend's photo is just not added
        let story = await TripStory.build(trip, library: library)
        #expect(story.assets.map(\.id) == ["a", "b", "unplaced"] && story.route.count == 2)
        #expect(await TripStory.choices(for: trip, library: library).flatMap(\.assets).map(\.id) == ["a", "b", "unplaced", "far"])
        #expect(try JSONDecoder().decode(SavedTrip.self, from: JSONEncoder().encode(trip)) == trip)
        // Taken out of one trip, an unplaced photo can be picked for the one before it.
        trip.removedAssetIDs = ["unplaced"]
        let before = SavedTrip(name: "Before", startDay: 20231230, endDay: 20231231)
        #expect(await TripStory.friendDays(for: before, others: [trip], library: library).flatMap(\.assets).map(\.id) == ["unplaced", "friend"])
    }

    @Test func mapPhotosLeaveOutHomeThePlaneAndWhatWasTakenOut() async {
        let home = (1...7).map { shot("home-\($0)", -7 * $0) } + [shot("packing", 0, hour: 1)]
        let photos = home + [shot("window", 0, hour: 8, lon: -110), shot("a", 0, hour: 9, lon: -120), shot("a2", 0, hour: 11, lon: -120), shot("b", 1, lon: -120),
                             shot("out", 1, hour: 14, lon: -120), shot("unplaced", 1, lat: nil), shot("after", 3, lon: -120)]
        let trip = SavedTrip(name: "West", startDay: 20240101, endDay: 20240102, removedAssetIDs: ["out"])
        #expect(await TripStory.mapPhotoIDs(for: [trip], assets: photos) == [trip.id: ["a", "a2", "b"]])
        #expect(photos.filter(trip.covers).map(\.id) == ["packing", "window", "a", "a2", "b", "unplaced"])
        #expect(await TripStory.mapPhotoIDs(for: [], assets: photos).isEmpty)
    }

    @Test func aTripOverNewYearBelongsToBothYears() {
        let trip = SavedTrip(name: "Snow", startDay: 20251230, endDay: 20260102)
        #expect((2024...2027).filter(trip.touches) == [2025, 2026])
    }

    @Test func namesUseSixtyPercentAndPartsConnectThroughIntermediatePlaces() {
        let ground = (0..<5).map { i in
            shot("\(i)", i, lat: 0, lon: Double(i + 1) * 8, city: i < 3 ? "Port" : "Coast",
                 country: i < 3 ? "Italy" : "France")
        }
        let parts = TripSuggestions.parts(of: ground, states: [:])
        #expect(parts.count == 1 && parts.first?.name == "Port")
        let mixed = ground.map { asset in var copy = asset; copy.city = nil; return copy }
        #expect(TripSuggestions.parts(of: mixed, states: [:]).first?.name == "Italy & France")
    }

    @Test func twoShortStopsBothContributeToTheName() {
        let ground = [shot("a", 0, hour: 1, lon: -120, city: "West"),
                      shot("b", 0, hour: 2, lon: -90, city: "East"),
                      shot("c", 0, hour: 3, lon: -90, city: "East")]
        let parts = TripSuggestions.parts(of: ground, states: [:])
        #expect(parts.map(\.onTheWay) == [false, false])
        #expect(TripSuggestions.name(parts) == "West & East")
    }

    @Test func largeLibrary() async {
        let photos = (0..<100_000).reversed().map { i in
            let day = i / 100
            let base = (500..<505).contains(day) ? -120.0 : -100.0
            return shot("\(i)", day, hour: Double(i % 100) / 5, lon: base + Double(i) / 10_000_000)
        }
        let clock = ContinuousClock()
        let start = clock.now
        let index = await TripSuggestions.prepare(photos)
        #expect(index.usual.count == photos.count - 500)
        #expect(await TripSuggestions.suggestions(in: index).map(\.count) == [500])
        #expect(start.duration(to: clock.now) < .seconds(5))
    }
}

@MainActor
struct TripStoreTests {
    @Test func roundTripAccountsAndDamagedFile() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let server = URL(filePath: "/")
        func open() -> TripStore { TripStore(server: server, directory: directory, defaults: defaults) }
        let store = open()
        store.load(userID: "a")
        var first = SavedTrip(name: "First", startDay: 20240101, endDay: 20240130)
        let second = SavedTrip(name: "Second", startDay: 20240105, endDay: 20240106)
        try store.add(second)
        try store.add(first)
        first.includesPlane = false
        try store.update(first)
        try store.hideSuggestion("dates")
        let offline = open()
        #expect(offline.trips == [first, second] && offline.last == first && offline.hiddenSuggestions == ["dates"])
        var edited = second
        edited.name = "Winter trip"
        edited.endDay = 20240201
        edited.includesUnplaced = false
        try offline.update(edited)
        #expect(open().last == edited && open().trips.count == 2)
        try offline.update(second)
        offline.load(userID: "b")
        #expect(offline.trips.isEmpty && offline.hiddenSuggestions.isEmpty)
        offline.load(userID: "a")
        try offline.remove(first.id)
        #expect(open().trips == [second])
        let file = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let damaged = Data("damaged".utf8)
        try damaged.write(to: file)
        let recovered = open()
        #expect(recovered.loadError != nil && recovered.trips.isEmpty)
        try recovered.add(first)
        let backup = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first { $0 != file })
        #expect(try Data(contentsOf: backup) == damaged)
        #expect(open().trips == [first])
    }

    @Test func olderTripDefaults() throws {
        let trip = try JSONDecoder().decode(SavedTrip.self, from: Data(#"{"startDay":20240101}"#.utf8))
        #expect(trip.endDay == trip.startDay && trip.includesPlane && trip.includesUnplaced && trip.addedAssetIDs.isEmpty)
    }
}

struct PlaceStateTests {
    private actor Requests {
        var calls: [String: Int] = [:]
        var active = 0
        var peak = 0

        func fetch(_ id: String) async throws -> String? {
            calls[id, default: 0] += 1
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            try await Task.sleep(for: .milliseconds(2))
            if id == "0", calls[id] == 1 { throw CocoaError(.fileReadUnknown) }
            return "Region"
        }
    }

    @Test func citiesAreBoundedCachedAndRetried() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "states.json")
        let requests = Requests()
        let states = PlaceStates(file: file, stateForAsset: requests.fetch)
        var samples: [TripCity: String] = [:]
        for i in 0..<9 {
            let asset = Asset(id: "\(i)", fileCreatedAt: Date(), localOffsetHours: 0, isImage: true, ratio: 1,
                              isFavorite: false, isTrashed: false, city: "City \(i)", country: "Country")
            samples[try #require(TripCity(asset))] = asset.id
        }
        async let first = states.resolve(samples)
        async let second = states.resolve(samples)
        _ = await (first, second)
        #expect(await requests.peak <= 4)
        let calls = await requests.calls
        #expect(calls["0"] == 2 && calls.values.reduce(0, +) == 10)
        let offline = PlaceStates(file: file) { _ in Issue.record("Unexpected request for a cached city"); return nil }
        #expect(await offline.resolve(samples).count == samples.count)
    }

    @Test func cityWithoutStateIsAskedOnce() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "states.json")
        let asset = Asset(id: "a", fileCreatedAt: Date(), localOffsetHours: 0, isImage: true, ratio: 1,
                          isFavorite: false, isTrashed: false, city: "Singapore", country: "Singapore")
        let samples = [try #require(TripCity(asset)): asset.id]
        #expect(await PlaceStates(file: file) { _ in nil }.resolve(samples).isEmpty)
        let again = PlaceStates(file: file) { _ in Issue.record("Asked again for a city without a state"); return nil }
        #expect(await again.resolve(samples).isEmpty)
    }
}

@MainActor
struct PlacesTripTests {
    @Test func showingATripPicksItsYearAndStaysOnIt() throws {
        let session = Session(stored: StoredSession(serverURL: URL(string: "http://127.0.0.1:9/\(UUID())")!, apiKey: "x"), ambient: Ambient())
        let user = UUID().uuidString
        session.trips.load(userID: user)
        let long = SavedTrip(name: "Long", startDay: 20240301, endDay: 20240310), short = SavedTrip(name: "Short", startDay: 20240305, endDay: 20240306)
        try session.trips.add(long)
        try session.trips.add(short)
        defer { for trip in [long, short] { try? session.trips.remove(trip.id) } }
        let places = session.places
        places.show(short)
        #expect(places.year == 2024 && places.trips == [long, short] && places.currentTrip == short)   // not the one around it
        places.startYear()   // opening Places afterwards keeps the trip
        #expect(places.currentTrip == short)
        places.show(long)
        #expect(places.currentTrip == long)
    }
}

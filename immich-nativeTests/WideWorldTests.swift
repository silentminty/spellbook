import Foundation
import Testing
@testable import immich_native

/// `days` counts back from the newest: photo 0 is taken later than photo 1.
nonisolated private func photo(
    _ id: String, days: Int = 0, ratio: Double = 4, sphere: Bool = false, image: Bool = true,
    trashed: Bool = false
) -> Asset {
    let date = LocalClock.date(year: 2025, month: 6, day: 1).addingTimeInterval(Double(-days) * 86400)
    return Asset(
        id: id, fileCreatedAt: date, localOffsetHours: 0, isImage: image, ratio: ratio,
        isFavorite: false, isTrashed: trashed, projectionType: sphere ? "EQUIRECTANGULAR" : nil)
}

nonisolated struct WideWorldRulesTests {
    private let library = [
        photo("pano", days: 1), photo("banner", days: 2), photo("sphere", days: 3, ratio: 2, sphere: true),
        photo("narrow", ratio: 2.29), photo("edge", days: 4, ratio: 2.3), photo("tall", ratio: 0.25),
        photo("video", image: false), photo("trashed", trashed: true), photo("gone"),
    ]

    private func places(_ cameraIDs: Set<String>?) -> [String] {
        let candidates = WideWorldRules.candidates(in: library, removed: ["gone"])
        return WideWorldRules.places(candidates, cameraIDs: cameraIDs).map(\.id)
    }

    @Test func panoramasNeedCameraDetailsAndSpheresDont() {
        // Newest first; the banner has no camera details.
        #expect(places(["pano", "edge", "narrow", "tall", "video", "trashed", "gone"]) == ["pano", "sphere", "edge"])
        #expect(places(nil) == ["sphere"])
        #expect(places([]) == ["sphere"])
    }

    @Test func cameraListIsOnlyNeededForWidePhotos() {
        #expect(WideWorldRules.needsCameraList(WideWorldRules.candidates(in: library)))
        #expect(
            !WideWorldRules.needsCameraList(
                WideWorldRules.candidates(in: [photo("s", sphere: true), photo("n", ratio: 1)])))
    }

    @Test func homeCountsOnlySpheresByItself() {
        func availability(_ assets: [Asset]) -> SpellAvailability {
            Spells.availability(.wideWorld, assets: assets, namedPeopleCount: 0, today: Date())
        }
        #expect(availability([photo("s", sphere: true)]).isAvailable)
        #expect(availability([photo("p")]) == WideWorldRules.unavailable)
    }

    @Test func sweep() {
        #expect(WideWorldRules.sweep(ratio: 2.5, isSphere: false) == 2.5)
        #expect(WideWorldRules.sweep(ratio: 9, isSphere: false) == 5.2)
        #expect(WideWorldRules.sweep(ratio: 2, isSphere: true) == 2 * .pi)
    }

    private func place(
        _ ids: [String], known: Set<String>? = nil, shown: [String] = [], pick: WideWorldRules.Pick? = nil,
        day: Int = 2, canDraw: Bool = true, seed: UInt64 = 1
    ) -> String? {
        var rng = SeededGenerator(seed: seed)
        return WideWorldRules.place(
            in: ids.enumerated().map { photo($1, days: $0) }, known: known, shown: shown,
            pick: pick, day: day, canDraw: canDraw, using: &rng)?.id
    }

    @Test func newOnesGoFirstNewestOfThem() {
        #expect(place(["a", "b", "c"], known: ["a"], pick: .init(day: 2, id: "a")) == "b")
        // A first look hasn't happened, so nothing is new.
        #expect(place(["a", "b"], pick: .init(day: 2, id: "b")) == "b")
    }

    @Test func dayKeepsItsPick() {
        #expect(place(["a", "b", "c"], known: ["a", "b", "c"], pick: .init(day: 2, id: "c")) == "c")
    }

    @Test func drawsNeverShownThenLongestAgo() {
        for seed in 0..<20 as Range<UInt64> {
            #expect(place(["a", "b", "c"], shown: ["a", "c"], seed: seed) == "b")
        }
        #expect(place(["a", "b", "c"], shown: ["gone", "b", "c", "a"]) == "b")
        #expect(Set((0..<40 as Range<UInt64>).map { place(["a", "b", "c"], seed: $0) }) == ["a", "b", "c"])
    }

    @Test func incompleteCollectionDrawsNothing() {
        #expect(place(["a"], pick: .init(day: 1, id: "a"), canDraw: false) == "a")
        #expect(place(["a"], pick: .init(day: 2, id: "other"), canDraw: false) == nil)
        #expect(place(["a"], canDraw: false) == nil)
        #expect(place([]) == nil)
    }
}

@MainActor final class WideWorldStoreTests {
    private let suite = "wide-world-test-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let server = URL(string: "https://wide.example")!
    private var today = LocalClock.date(year: 2026, month: 3, day: 1)
    private var files: [URL] = []
    private var lookups = 0

    init() { defaults = UserDefaults(suiteName: suite)! }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    private actor Server {
        var ids: [String]
        var fails = false
        var requests = 0

        init(_ ids: [String]) { self.ids = ids }
        func set(_ ids: [String], fails: Bool = false) {
            self.ids = ids
            self.fails = fails
        }

        func search(_ body: MetadataSearchBody) throws -> SearchAssetsPageDTO {
            requests += 1
            if fails { throw CocoaError(.fileReadUnknown) }
            guard body.filter.originalFileName == nil else { return SearchAssetsPageDTO(items: []) }
            return SearchAssetsPageDTO(
                items: try ids.map { id in
                    let json =
                        #"{"id":"\#(id)","originalFileName":"","type":"IMAGE","fileCreatedAt":"2023-01-01T12:00:00Z"}"#
                    return try ImmichCoding.decoder().decode(AssetDTO.self, from: Data(json.utf8))
                })
        }
    }

    /// A store with its own camera list, as after a launch with nothing cached.
    private func store(_ list: Server, onHome: Bool = true) -> WideWorldStore {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        files.append(file)
        let store = WideWorldStore(server: server, defaults: defaults, seed: 7, now: { [unowned self] in today })
        store.setOnHome(onHome)
        store.configure(
            camera: CameraPhotoStore(file: file, rest: .zero) { try await list.search($0) },
            landmark: { [unowned self] _ in
                lookups += 1; return .init(name: "Denali", state: "Alaska")
            })
        return store
    }

    private func update(_ store: WideWorldStore, _ assets: [Asset], removed: Set<String> = [], complete: Bool = true)
        async
    {
        await store.updateLibrary(assets, removed: removed, complete: complete).value
    }

    @Test func loadsTheCameraListOnlyForWidePhotos() async {
        let list = Server([])
        let store = store(list)
        await update(store, [photo("s", sphere: true), photo("n", ratio: 1)])
        #expect(await list.requests == 0)
        #expect(store.places.map(\.id) == ["s"] && store.today?.id == "s")
        #expect(store.spellAvailability == .available)
    }

    @Test func offHomeTheCameraListWaitsForThePage() async throws {
        let list = Server(["p"])
        let store = store(list, onHome: false)
        await update(store, [photo("p")])
        #expect(await list.requests == 0)
        #expect(store.places.isEmpty && store.spellAvailability == nil)
        let page = Task { await store.pageIsOpen() }
        while store.today == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.today?.id == "p")
        page.cancel()
    }

    @Test func emptyLibraryIsUnavailable() async {
        let store = store(Server([]))
        #expect(store.spellAvailability == nil)
        await update(store, [], complete: false)
        #expect(store.spellAvailability == nil)
        await update(store, [])
        #expect(store.spellAvailability == WideWorldRules.unavailable && store.today == nil)
    }

    @Test func aFailedLoadStillShowsSpheres() async {
        let list = Server([])
        await list.set([], fails: true)
        let store = store(list)
        await update(store, [photo("p")])
        #expect(store.places.isEmpty && store.spellAvailability == WideWorldRules.unavailable)
        await update(store, [photo("p"), photo("s", days: 1, sphere: true)])
        #expect(store.today?.id == "s")
    }

    @Test func aHalfLoadedFirstLookMakesNothingNew() async {
        let store = store(Server(["a", "b"]))
        let both = [photo("a"), photo("b", days: 1)]
        await update(store, [both[1]], complete: false)
        #expect(store.places.map(\.id) == ["b"] && store.today == nil)
        await update(store, both)
        let first = store.today?.id
        #expect(first != nil)
        // The other one isn't new: the day keeps its place.
        await update(store, both)
        #expect(store.today?.id == first)
    }

    @Test func aCameraListThatFailedDoesNotMakePanoramasNewLater() async {
        let list = Server([])
        await list.set([], fails: true)
        let assets = [photo("s", days: 2, sphere: true), photo("p", days: 1)]
        let offline = store(list)
        await update(offline, assets)
        #expect(offline.today?.id == "s")
        await list.set(["p"])
        let online = store(list)
        await update(online, assets)
        #expect(online.places.map(\.id) == ["p", "s"] && online.today?.id == "s")
    }

    @Test func aNewPhotoGoesFirstUntilOpened() async {
        let store = store(Server([]))
        let old = photo("old", days: 5, sphere: true)
        await update(store, [])  // An empty first look counts.
        await update(store, [old])
        #expect(store.today?.id == "old")
        store.markOpened("old")
        await update(store, [photo("new", sphere: true), photo("newer", days: -1, sphere: true), old])
        #expect(store.today?.id == "newer")
        store.markOpened("newer")
        #expect(store.today?.id == "new")
        store.markOpened("new")
        #expect(store.today?.id == "new")
    }

    @Test func theTileKeepsThePhotoThePageWasLeftOn() async {
        let store = store(Server([]))
        let photos = [photo("a", sphere: true), photo("b", days: 1, sphere: true), photo("c", days: 2, sphere: true)]
        await update(store, photos)
        for id in ["c", "a", "b"] {
            store.keepOnTile(id)
            #expect(store.today?.id == id)
            await update(store, photos)
            #expect(store.today?.id == id)
        }
        store.keepOnTile("gone")
        #expect(store.today?.id == "b")
    }

    @Test func aDifferentPlaceEachDayUntilAllHaveHadOne() async {
        let store = store(Server([]))
        let assets = (0..<4).map { photo("s\($0)", days: $0, sphere: true) }
        await update(store, assets)
        var seen: [String] = []
        for _ in 0..<8 {
            seen.append(store.today!.id)
            today = today.addingTimeInterval(86400)
            store.refresh()
        }
        #expect(Set(seen.prefix(4)).count == 4)
        #expect(Array(seen.suffix(4)) == Array(seen.prefix(4)))
    }

    @Test func todayStaysThroughRemovalsAndRelaunchUnlessItIsGone() async {
        let assets = (0..<4).map { photo("s\($0)", days: $0, sphere: true) }
        let first = store(Server([]))
        await update(first, assets)
        let id = first.today!.id
        let other = assets.first { $0.id != id }!.id
        await update(first, assets, removed: [other], complete: false)
        #expect(first.today?.id == id && first.places.count == 3)

        let relaunched = store(Server([]))
        await update(relaunched, assets)
        #expect(relaunched.today?.id == id)
        await update(relaunched, assets, removed: [id], complete: false)
        #expect(relaunched.today != nil && relaunched.today?.id != id)
    }

    // MARK: 360° or not

    @Test func onlyAWholeSphereIsA360Photo() {
        func kind(_ ratio: Double) -> Bool? {
            WideWorldRules.candidate(photo("a", ratio: ratio, sphere: true))?.isPhotoSphere
        }
        #expect(kind(2) == true)
        // Phones mark panoramas the same way: they count, also narrow ones, as panoramas.
        #expect(kind(4) == false && kind(1.4) == false)
        #expect(kind(0.66) == nil)
        let marked = WideWorldRules.candidates(in: [photo("a", ratio: 1.4, sphere: true)])
        #expect(WideWorldRules.places(marked, cameraIDs: nil).count == 1 && !WideWorldRules.needsCameraList(marked))
    }

    @Test func anUnmarked360PhotoIsFoundByItsShape() {
        let found = WideWorldRules.unmarked(in: [
            photo("a", ratio: 2), photo("b", ratio: 1.5), photo("c", ratio: 2, sphere: true),
        ])
        #expect(found.map(\.id) == ["a"] && found[0].isPhotoSphere)
    }

    @Test func aPictureThatWrapsAround() {
        let width = 32, height = 16
        func picture(_ gray: (_ x: Double, _ y: Double) -> Double) -> [UInt8] {
            (0..<height).flatMap { y in
                (0..<width).flatMap { x -> [UInt8] in
                    let v = UInt8(255 * gray(Double(x) / Double(width - 1), Double(y) / Double(height - 1)))
                    return [v, v, v, 255]
                }
            }
        }
        func wraps(_ pixels: [UInt8]) -> Bool { WideWorldRules.wraps(rgba: pixels, width: width, height: height) }
        #expect(wraps(picture { x, y in 0.5 + 0.4 * sin(x * 2 * .pi) * sin(y * .pi) }))
        // The sides don't meet.
        #expect(!wraps(picture { x, y in x * sin(y * .pi) }))
        // The sky isn't one point.
        #expect(!wraps(picture { x, y in 0.5 + 0.4 * sin(x * 2 * .pi) * (1 - y) }))
        #expect(!wraps([]))
    }

    @Test func aPlaceWithoutATownIsLookedUpOnce() async throws {
        var here = photo("s", sphere: true)
        here.country = "United States"
        (here.latitude, here.longitude) = (63.43, -150.31)
        for _ in 0..<2 {
            // The second time from what the first one kept.
            let store = store(Server([]))
            await update(store, [here])
            for _ in 0..<200 where store.name(for: here)?.region == nil { try await Task.sleep(for: .milliseconds(5)) }
            #expect(store.name(for: here)?.spoken == "Denali, Alaska")
            #expect(store.visits.map(\.id) == ["s"])
        }
        #expect(lookups == 1)
    }
}

nonisolated struct WideWorldVisitTests {
    private func taken(_ id: String, hoursAgo: Double, at point: (Double, Double)? = nil, city: String? = nil) -> Asset
    {
        var asset = Asset(
            id: id,
            fileCreatedAt: LocalClock.date(year: 2025, month: 6, day: 20).addingTimeInterval((12 - hoursAgo) * 3600),
            localOffsetHours: 0, isImage: true, ratio: 4, isFavorite: false, isTrashed: false, projectionType: nil)
        (asset.latitude, asset.longitude, asset.city) = (point?.0, point?.1, city)
        return asset
    }

    private func ids(_ places: [Asset]) -> [[String]] { WideWorldVisit.visits(in: places).map { $0.photos.map(\.id) } }

    @Test func photosOfOnePlaceFromTheSameDaysAreOneVisit() {
        let here = (60.18, -149.64), near = (60.10, -149.45), far = (61.2, -149.9)
        #expect(
            ids([
                taken("a", hoursAgo: 0, at: here), taken("b", hoursAgo: 20, at: near),
                taken("c", hoursAgo: 80, at: here),
            ])
                == [["a", "b", "c"]])
        // Another place in between doesn't split it, and coming back later is another visit.
        #expect(
            ids([
                taken("a", hoursAgo: 0, at: here), taken("x", hoursAgo: 5, at: far), taken("b", hoursAgo: 9, at: here),
                taken("c", hoursAgo: 200, at: here),
            ]) == [["a", "b"], ["x"], ["c"]])
    }

    @Test func a360PhotoComesFirstInItsVisit() {
        var sphere = taken("s", hoursAgo: 2)
        sphere.projectionType = "EQUIRECTANGULAR"
        let places = [taken("a", hoursAgo: 0), taken("b", hoursAgo: 1), sphere, taken("c", hoursAgo: 3)]
        #expect(ids(places) == [["s", "a", "b", "c"]])
        #expect(WideWorldVisit.visits(in: places)[0].year == 2025)
    }

    @Test func withoutLocationsOnlyTheDayTells() {
        #expect(
            ids([taken("a", hoursAgo: 0), taken("b", hoursAgo: 3), taken("c", hoursAgo: 30)]) == [["a", "b"], ["c"]])
        #expect(ids([taken("a", hoursAgo: 0, at: (1, 1)), taken("b", hoursAgo: 1)]) == [["a"], ["b"]])
        #expect(ids([]) == [])
    }

    @Test func countLine() {
        #expect(
            WideWorldRules.countLine(WideWorldVisit.visits(in: [taken("a", hoursAgo: 0)])) == "1 photo from 1 visit")
        #expect(
            WideWorldRules.countLine(
                WideWorldVisit.visits(in: [taken("a", hoursAgo: 0), taken("b", hoursAgo: 1), taken("c", hoursAgo: 99)]))
                == "3 photos from 2 visits")
    }
}

nonisolated struct WideWorldNameTests {
    private func name(
        _ city: String?, _ country: String?, state: String? = nil, landmark: WideWorldName.Landmark? = nil
    ) -> WideWorldName? {
        var asset = photo("a")
        (asset.city, asset.country) = (city, country)
        return WideWorldName(asset, state: state, landmark: landmark)
    }

    @Test func townThenItsStateOrCountry() {
        #expect(name("Memphis", "United States of America", state: "Florida")?.spoken == "Memphis, Florida")
        #expect(name("Memphis", "United States of America")?.spoken == "Memphis, United States")
        #expect(name("Nicolosi", "Italy", state: "Sicily")?.spoken == "Nicolosi, Italy")
        #expect(name("New York", "United States", state: "New York")?.spoken == "New York")
    }

    @Test func withoutATownTheLandmarkThenTheStateThenTheCountry() {
        #expect(
            name(nil, "United States", landmark: .init(name: "Denali National Park", state: "Alaska"))?.spoken
                == "Denali National Park, Alaska")
        #expect(
            name("", "United States", landmark: .init(state: "Alaska"))
                == name(nil, nil, landmark: .init(state: "Alaska")))
        #expect(name(nil, "United States", landmark: .init(state: "Alaska"))?.spoken == "Alaska")
        #expect(name(nil, "United States")?.spoken == "United States")
        #expect(name(nil, nil) == nil)
    }

    @Test func abbreviatedStatesAreSpelledOut() {
        #expect(WideWorldName.fullState("AK") == "Alaska")
        #expect(WideWorldName.fullState("Southern Region") == "Southern Region")
        #expect(WideWorldName.fullState("") == nil)
    }
}

nonisolated struct WideWorldPathTests {
    private let phone = WideWorldPath(size: CGSize(width: 390, height: 844), count: 40)

    @Test func theVisitYouAreAtStandsInTheMiddle() {
        for place in [0, 7, 39] {
            let ring = phone.ring(place, position: Double(place))
            #expect(abs(ring.center.x - 195) < 1e-9 && abs(ring.center.y - 520) < 1e-9 && ring.radius == 122)
        }
    }

    @Test func ringsGetSmallerAndHigherTowardTheHorizon() {
        let rings = phone.visible(position: 3).map { phone.ring($0, position: 3) }
        #expect(rings.count == WideWorldPath.reach + 1)
        for (near, far) in zip(rings, rings.dropFirst()) {
            #expect(far.radius < near.radius && far.center.y < near.center.y)
        }
        #expect(phone.visible(position: 39) == [39])
        #expect(WideWorldPath(size: phone.size, count: 0).visible(position: 0).isEmpty)
    }

    @Test func nothingJumpsWhileScrolling() {
        for step in 0..<400 {
            let a = Double(step) / 100, b = a + 0.01
            for index in phone.visible(position: b)
            where WideWorldPath.opacity(Double(index) - b) > 0 && Double(index) - a > -0.6 {
                let from = phone.ring(index, position: a), to = phone.ring(index, position: b)
                #expect(hypot(to.center.x - from.center.x, to.center.y - from.center.y) < 25)
            }
        }
    }

    @Test func scrollingFollowsTheFingerAndRestsAtAVisit() {
        #expect(phone.position(offset: phone.offset(position: 12.25)) == 12.25)
        // The newest visit is at the far end of the scroll view, so pulling down goes back in time.
        #expect(phone.offset(position: 0) > phone.offset(position: 1))
        #expect(phone.resting(offset: phone.offset(position: 4.4)) == phone.offset(position: 4))
        #expect(phone.resting(offset: phone.offset(position: -3)) == phone.offset(position: 0))
    }

    @Test func thePathEndsAtTheOldestVisit() {
        #expect(phone.spots(position: 39).isEmpty)
        #expect(!phone.spots(position: 0).isEmpty)
        #expect(WideWorldPath(size: phone.size, count: 1).spots(position: 0).isEmpty)
    }
}

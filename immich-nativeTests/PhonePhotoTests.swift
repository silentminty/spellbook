import Foundation
import Testing
@testable import immich_native

@MainActor
struct PhonePhotoTests {
    private static let now = ImmichCoding.parseDate("2024-12-20")!.addingTimeInterval(43_200)

    actor Server: TimelineSource {
        var months: [String: [Asset]]
        init(_ months: [String: [Asset]] = [:]) { self.months = months }
        func set(_ month: String, _ assets: [Asset]) { months[month] = assets }

        func timelineMonths(trashed: Bool) async throws -> [TimeBucketDTO] {
            let list = months.map { ["timeBucket": $0.key, "count": $0.value.count] as [String: Any] }
            return try JSONDecoder().decode([TimeBucketDTO].self, from: JSONSerialization.data(withJSONObject: list))
        }
        func timelineAssets(in month: String, trashed: Bool) async throws -> [Asset] { months[month] ?? [] }
    }

    actor Phone: PhoneLibrary {
        var photos: [PhoneLibraryPhoto] = []
        var checksums: [String: [String]] = [:]
        var allowed = true
        private(set) var reads = 0

        func add(_ name: String, _ asset: Asset, checksum: String?) {
            photos.append(PhoneLibraryPhoto(localIdentifier: name, modified: nil, asset: asset))
            checksums[name] = checksum.map { [$0] }
        }
        func remove(_ name: String) { photos.removeAll { $0.localIdentifier == name } }
        func refuse() { allowed = false }
        func hasAccess(asks: Bool) -> Bool { allowed }
        func photos(since date: Date) -> [PhoneLibraryPhoto] { photos.filter { $0.asset.fileCreatedAt >= date } }
        func checksums(of localIdentifier: String, allowsDownload: Bool) -> [String]? {
            reads += 1
            return checksums[localIdentifier]
        }
    }

    /// The checksums the server has, with their asset IDs.
    actor Uploads {
        var ids: [String: String] = [:]
        var isOffline = false
        func set(_ checksum: String, _ id: String?) { ids[checksum] = id }
        func goOffline() { isOffline = true }
        func find(_ checksums: [String]) throws -> [String: String] {
            if isOffline { throw ImmichError.offline }
            return ids.filter { checksums.contains($0.key) }
        }
    }

    private struct Setup {
        let server: Server
        let phone = Phone()
        let uploads = Uploads()
        let timeline: TimelineStore
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

        @MainActor init(_ months: [String: [Asset]] = [:]) {
            server = Server(months)
            timeline = TimelineStore(
                source: server,
                cache: BucketDiskCache(server: URL(string: "http://\(UUID().uuidString).test")!, name: "main"),
                retryDelays: [])
        }

        @MainActor func store(name: String = "a.json") -> PhonePhotoStore {
            let store = PhonePhotoStore(library: phone, timeline: timeline, now: { PhonePhotoTests.now }) {
                [uploads] in try await uploads.find($0)
            }
            store.configure(folder: folder, name: name)
            return store
        }

        @MainActor var shown: [String] { timeline.shownMonths.flatMap { $0 }.map(\.id) }
    }

    private func photo(_ id: String, daysAgo: Double) -> Asset {
        Asset(
            id: id, fileCreatedAt: Self.now.addingTimeInterval(-daysAgo * 86_400), localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }

    private func phonePhoto(_ name: String, daysAgo: Double) -> Asset { photo(Asset.phoneID(name), daysAgo: daysAgo) }

    // MARK: Merging

    @Test func phonePhotosGoWhereTheyWereTaken() {
        let server = [photo("a", daysAgo: 1), photo("b", daysAgo: 3)]
        let phone = [0.5, 2, 4].map { PhonePhoto(asset: phonePhoto("\($0)", daysAgo: $0)) }
        #expect(
            PhonePhoto.merge(phone.reversed(), into: server).map(\.id)
                == ["phone:0.5", "a", "phone:2.0", "b", "phone:4.0"])
    }

    @Test func theCopyTakesThePhonePhotosPlace() {
        let phone = [PhonePhoto(asset: phonePhoto("p", daysAgo: 1), serverID: "copy")]
        #expect(PhonePhoto.merge(phone, into: [photo("b", daysAgo: 3)]).map(\.id) == ["phone:p", "b"])
        #expect(PhonePhoto.merge(phone, into: [photo("copy", daysAgo: 1)]).map(\.id) == ["copy"])
    }

    // MARK: Timeline

    @Test func theServersMonthsStayAsTheyAre() async {
        let setup = Setup(["2024-12-01": [photo("a", daysAgo: 1)]])
        await setup.timeline.refresh()
        let library = setup.timeline.serverRevision, revision = setup.timeline.revision
        setup.timeline.showPhonePhotos([PhonePhoto(asset: phonePhoto("p", daysAgo: 0))])
        #expect(setup.shown == ["phone:p", "a"])
        #expect(setup.timeline.shownBuckets.first?.shownCount == 2)
        #expect(setup.timeline.loadedAssets.map(\.id) == ["a"])
        #expect(setup.timeline.totalCount == 1)
        #expect(setup.timeline.serverRevision == library)
        #expect(setup.timeline.revision > revision)
        #expect(setup.timeline.asset("phone:p") != nil)
        #expect(setup.timeline.bucket(containing: "phone:p")?.id == "2024-12-01")
    }

    @Test func aMonthOnlyThePhoneHasShowsToo() async {
        let setup = Setup(["2024-11-01": [photo("n", daysAgo: 30)]])
        await setup.timeline.refresh()
        setup.timeline.showPhonePhotos([PhonePhoto(asset: phonePhoto("p", daysAgo: 0))])
        #expect(setup.shown == ["phone:p", "n"])
        #expect(setup.timeline.buckets.count == 1)
        let id = setup.timeline.shownBuckets[0].id
        #expect(setup.timeline.bucket(id)?.shownCount == 1)
        // The server gets its first photo of that month.
        await setup.server.set("2024-12-01", [photo("a", daysAgo: 1)])
        await setup.timeline.refresh()
        #expect(setup.shown == ["phone:p", "a", "n"])
        #expect(setup.timeline.shownBuckets.count == 2)
        // And loses it again.
        setup.timeline.remove(["a"])
        #expect(setup.shown == ["phone:p", "n"])
        setup.timeline.showPhonePhotos([])
        #expect(setup.shown == ["n"])
        #expect(setup.timeline.shownBuckets.count == 1)
    }

    // MARK: Finding

    @Test func onlyPhotosTheServerLacksShow() async {
        let setup = Setup()
        await setup.phone.add("new", phonePhoto("new", daysAgo: 0), checksum: "1")
        await setup.phone.add("there", phonePhoto("there", daysAgo: 1), checksum: "2")
        await setup.phone.add("unread", phonePhoto("unread", daysAgo: 2), checksum: nil)
        await setup.phone.add("old", phonePhoto("old", daysAgo: 31), checksum: "3")
        await setup.uploads.set("2", "server")
        await setup.store().scan()
        #expect(setup.shown == ["phone:new"])
    }

    @Test func anUploadedPhotoIsReplacedByItsCopy() async {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        let store = setup.store()
        await store.scan()
        #expect(setup.shown == ["phone:p"])
        await setup.uploads.set("1", "copy")
        let uploaded = await store.recheck()
        #expect(uploaded == ["phone:p"])
        // Until the timeline has the copy, the phone's photo stays.
        #expect(setup.shown == ["phone:p"])
        await setup.server.set("2024-12-01", [photo("copy", daysAgo: 0)])
        await setup.timeline.refresh()
        #expect(setup.shown == ["copy"])
        store.replaced(uploaded)
        #expect(setup.shown == ["copy"])
    }

    @Test func aPhotoTheServerOnceHadDoesNotComeBack() async {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        await setup.uploads.set("1", "copy")
        let store = setup.store()
        await store.scan()
        await setup.uploads.set("1", nil)
        await store.scan()
        #expect(setup.shown.isEmpty)
    }

    @Test func aDeletedPhotoLeavesAtOnce() async throws {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        await setup.phone.add("q", phonePhoto("q", daysAgo: 1), checksum: "2")
        let store = setup.store()
        await store.scan()
        let deleted = try #require(store.remove(["phone:p"]))
        #expect(setup.shown == ["phone:q"])
        #expect(await store.copies(of: deleted).isEmpty)
        // A check that still lists it doesn't bring it back.
        await store.scan()
        #expect(setup.shown == ["phone:q"])
        // Recovered in Apple Photos, after a check without it.
        await setup.phone.remove("p")
        await store.scan()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        await store.scan()
        #expect(setup.shown == ["phone:p", "phone:q"])
    }

    @Test func aDeletedPhotosNewCopyIsFound() async throws {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        await setup.phone.add("q", phonePhoto("q", daysAgo: 1), checksum: "2")
        let store = setup.store()
        await store.scan()
        // One the last check knew of, and one uploaded since then.
        await setup.uploads.set("1", "copy")
        _ = await store.recheck()
        await setup.uploads.set("2", "later")
        let deleted = try #require(store.remove(["phone:p", "phone:q"]))
        #expect(setup.shown.isEmpty)
        #expect(await Set(store.copies(of: deleted)) == ["copy", "later"])
        await setup.uploads.goOffline()
        #expect(await store.copies(of: deleted) == ["copy"])
    }

    @Test func filesAreReadOnceAndRememberedAfterARelaunch() async {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 1), checksum: "1")
        await setup.store().scan()
        await SavedFiles.at(setup.folder).finish()
        await setup.uploads.goOffline()
        setup.timeline.showPhonePhotos([])
        // Taken after the last check: without a connection it shows, because nothing can have uploaded it here yet.
        await setup.phone.add("later", phonePhoto("later", daysAgo: -0.01), checksum: "2")
        let relaunched = PhonePhotoStore(library: setup.phone, timeline: setup.timeline, now: { Self.now }) {
            [uploads = setup.uploads] in try await uploads.find($0)
        }
        relaunched.configure(folder: setup.folder, name: "a.json")
        await relaunched.scan()
        #expect(setup.shown == ["phone:later", "phone:p"])
        #expect(await setup.phone.reads == 2)
    }

    @Test func nothingShowsWithoutAccess() async {
        let setup = Setup()
        await setup.phone.add("p", phonePhoto("p", daysAgo: 0), checksum: "1")
        await setup.phone.refuse()
        await setup.store().scan()
        #expect(setup.shown.isEmpty)
    }
}

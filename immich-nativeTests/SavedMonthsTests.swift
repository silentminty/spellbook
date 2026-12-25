import Foundation
import Testing
@testable import immich_native

@MainActor
struct SavedFilesTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appending(
            path: "saved-\(UUID().uuidString)", directoryHint: .isDirectory)
    }
    private func onDisk(_ folder: URL, _ name: String) -> [Int]? {
        SavedFiles.decode([Int].self, from: folder.appending(path: name))
    }

    @Test func theLastWriteOfAFileWins() async {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SavedFiles.at(folder)
        // The first ones take the longest.
        for size in stride(from: 40, through: 0, by: -1) {
            files.write(Array(repeating: size, count: size * 2_000 + 1), to: "a")
        }
        files.write([7], to: "b")
        await files.finish()
        #expect(onDisk(folder, "a") == [0])
        #expect(onDisk(folder, "b") == [7])
    }

    @Test func aReadSeesWhatWasJustHandedOver() async {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SavedFiles.at(folder)
        for value in 0..<20 {
            files.write(Array(repeating: value, count: 5_000), to: "a")
            #expect(await files.read([Int].self, from: "a")?.first == value)
        }
        #expect(await files.read([Int].self, from: "missing") == nil)
    }

    @Test func anEarlierWriteDoesNotOvertakeAClear() async {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = SavedFiles.at(folder)
        files.write(Array(repeating: 1, count: 200_000), to: "a")
        files.write(Array(repeating: 1, count: 200_000), to: "b")
        files.clear()
        files.write([2], to: "b")
        #expect(await files.read([Int].self, from: "a") == nil)
        #expect(await files.read([Int].self, from: "b") == [2])
        await files.finish()
        #expect(onDisk(folder, "a") == nil)
        #expect(onDisk(folder, "b") == [2])
    }

    @Test func aFolderHasOneOwner() {
        let first = folder(), second = folder()
        #expect(SavedFiles.at(first) === SavedFiles.at(first))
        #expect(SavedFiles.at(first) !== SavedFiles.at(second))
        for folder in [first, second] { try? FileManager.default.removeItem(at: folder) }
    }
}

@MainActor
struct SavedMonthsTests {
    private typealias Server = TimelineRefreshTests.Server
    private static let december = "2024-12-01", november = "2024-11-01", october = "2024-10-01"

    private final class Reads { var months: [String] = [] }

    private func photo(_ id: String, _ month: String = december) -> Asset {
        Asset(
            id: id, fileCreatedAt: ImmichCoding.parseDate(month)!.addingTimeInterval(86_400), localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }

    private func newCache() -> BucketDiskCache {
        BucketDiskCache(server: URL(string: "http://\(UUID().uuidString).test")!, name: "main")
    }
    private func remove(_ cache: BucketDiskCache) { try? FileManager.default.removeItem(at: cache.dir) }
    private func store(_ server: Server, _ cache: BucketDiskCache, trashed: Bool = false) -> TimelineStore {
        TimelineStore(source: server, cache: cache, trashed: trashed, retryDelays: [])
    }
    private func ids(_ store: TimelineStore) -> [String] { store.loadedAssets.map(\.id) }

    private func threeMonths() -> Server {
        Server([
            Self.december: [photo("d1"), photo("d2")],
            Self.november: [photo("n1", Self.november), photo("n2", Self.november)],
            Self.october: [photo("o1", Self.october)],
        ])
    }

    /// A store that has loaded and saved everything.
    private func loaded(_ server: Server, _ cache: BucketDiskCache) async -> TimelineStore {
        let store = store(server, cache)
        await store.loadAll()
        await store.finishSaving()
        return store
    }

    // MARK: Reading

    @Test func eachSavedMonthIsReadOnceAndNotFetched() async {
        let months = (0..<60).map { String(format: "%d-%02d-01", 2020 + $0 / 12, $0 % 12 + 1) }
        let server = Server(Dictionary(uniqueKeysWithValues: months.map { ($0, [photo("p" + $0, $0)]) }))
        var cache = newCache()
        defer { remove(cache) }
        _ = await loaded(server, cache)
        let requests = await server.monthRequests

        let reads = Reads()
        cache.onRead = { reads.months += $0 }
        let relaunched = store(server, cache)
        async let first: Void = relaunched.loadAll()
        async let second: Void = relaunched.loadAll()
        _ = await (first, second)
        #expect(reads.months.sorted() == months)
        #expect(relaunched.loadedAssets.count == 60)
        #expect(relaunched.hasCompleteSnapshot)
        #expect(await server.monthRequests == requests)
    }

    @Test func aSavedMonthWithAnotherCountIsFetched() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        _ = await loaded(server, cache)
        let before = await server.monthRequests
        await server.set(Self.november, [photo("n1", Self.november)])
        let relaunched = store(server, cache)
        await relaunched.loadAll()
        #expect(ids(relaunched) == ["d1", "d2", "n1", "o1"])
        #expect(await Array(server.requested.dropFirst(before)) == [Self.november])
    }

    @Test func anEditIsThereAfterARelaunch() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let first = await loaded(server, cache)
        for favorite in [true, false, true] { first.updateAsset("n2") { $0.isFavorite = favorite } }
        await first.finishSaving()
        let relaunched = store(server, cache)
        await relaunched.loadAll()
        #expect(relaunched.asset("n2")?.isFavorite == true)
        #expect(relaunched.asset("n1")?.isFavorite == false)
    }

    @Test func nothingFromBeforeComesBackAfterDroppingEverything() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let trash = store(server, cache, trashed: true)
        await trash.loadAll()
        await server.set(Self.december, [photo("x1"), photo("x2")])
        await trash.invalidate()
        await trash.loadAll()
        #expect(ids(trash) == ["x1", "x2", "n1", "n2", "o1"])
    }

    // MARK: Restoring

    @Test func aRestoredPhotosMonthIsFetchedAlsoWithTheSameCount() async throws {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let store = await loaded(server, cache)
        let before = await server.monthRequests
        // One restored, another deleted: still two photos.
        await server.set(Self.november, [photo("n1", Self.november), photo("back", Self.november)])
        await server.holdNextMonth()
        let reload = Task { await store.reload([Self.november]) }
        while await !server.isHolding { try await Task.sleep(for: .milliseconds(2)) }
        #expect(ids(store) == ["d1", "d2", "n1", "n2", "o1"])
        #expect(store.totalCount == 5)
        await server.release()
        await reload.value
        #expect(ids(store) == ["d1", "d2", "n1", "back", "o1"])
        #expect(await Array(server.requested.dropFirst(before)) == [Self.november])
    }

    @Test func offlineTheLibraryStaysAndTheMonthIsFetchedAfterARelaunch() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let store = await loaded(server, cache)
        await server.set(Self.november, [photo("n1", Self.november), photo("back", Self.november)])
        await server.fail(lists: 1)
        await store.reload([Self.november])
        #expect(ids(store) == ["d1", "d2", "n1", "n2", "o1"])
        await store.finishSaving()

        await server.fail(lists: 1, months: 10)
        let offline = self.store(server, cache)
        await offline.loadAll()
        #expect(ids(offline) == ["d1", "d2", "n1", "n2", "o1"])
        #expect(!offline.hasCompleteSnapshot)

        await server.fail()
        let before = await server.monthRequests
        let online = self.store(server, cache)
        await online.loadAll()
        #expect(ids(online) == ["d1", "d2", "n1", "back", "o1"])
        #expect(await Array(server.requested.dropFirst(before)) == [Self.november])
        await online.finishSaving()

        // Fetched once is enough.
        let after = await server.monthRequests
        await self.store(server, cache).loadAll()
        #expect(await server.monthRequests == after)
    }

    @Test func aRestoredPhotoInAMonthThatWasGoneIsFetched() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let store = await loaded(server, cache)
        // October lost its photo elsewhere, and its saved file stays behind with the same count as the new photo.
        await server.set(Self.october, [])
        await store.refresh()
        #expect(ids(store) == ["d1", "d2", "n1", "n2"])
        await server.set(Self.october, [photo("back", Self.october)])
        await store.reload([Self.october])
        #expect(ids(store) == ["d1", "d2", "n1", "n2", "back"])
    }

    @Test func restoringEverythingFetchesEveryMonthWithoutDroppingAny() async throws {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let store = await loaded(server, cache)
        let before = await server.monthRequests
        await server.holdNextMonth()
        let reload = Task { await store.reload(nil) }
        while await !server.isHolding { try await Task.sleep(for: .milliseconds(2)) }
        #expect(ids(store) == ["d1", "d2", "n1", "n2", "o1"])
        await server.release()
        await reload.value
        #expect(await server.requested.dropFirst(before).sorted() == [Self.october, Self.november, Self.december])
        #expect(store.hasCompleteSnapshot)
    }

    @Test func theTrashKnowsWhichMonthsToFetch() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let trash = store(server, cache, trashed: true)
        #expect(trash.listedMonths == nil)
        await trash.loadList()
        #expect(trash.listedMonths == [Self.december, Self.november, Self.october])
        #expect(trash.months(of: ["d1"]) == nil)
        await trash.loadAll()
        #expect(trash.months(of: ["d1", "d2"]) == [Self.december])
        #expect(trash.months(of: ["d2", "o1"]) == [Self.december, Self.october])
        #expect(trash.months(of: ["d2", "unknown"]) == nil)
        await server.fail(lists: 1)
        await trash.loadList()
        #expect(trash.listedMonths == nil)
    }

    // MARK: Lookup

    /// The quick way has to agree with a search through every photo.
    private func check(_ store: TimelineStore, _ known: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for id in known + ["unknown"] {
            let bucket = store.buckets.first { $0.assets?.contains { $0.id == id } == true }
            #expect(store.bucket(containing: id) === bucket, "\(id)", sourceLocation: sourceLocation)
            #expect(store.asset(id) == bucket?.assets?.first { $0.id == id }, "\(id)", sourceLocation: sourceLocation)
        }
    }

    @Test func aPhotoIsFoundByIDAfterEveryKindOfChange() async {
        let server = threeMonths(), cache = newCache()
        defer { remove(cache) }
        let all = ["d1", "d2", "n1", "n2", "o1", "new"]
        let store = await loaded(server, cache)
        check(store, all)
        #expect(store.asset("n2")?.id == "n2")

        let deleted = store.remove(["d1", "o1"])
        check(store, all)
        #expect(store.asset("d1") == nil)
        #expect(store.asset("d2")?.id == "d2")

        store.rollback(deleted)
        check(store, all)
        #expect(store.asset("o1")?.id == "o1")

        store.updateAsset("d2") { $0.isFavorite = true }
        check(store, all)
        #expect(store.asset("d2")?.isFavorite == true)

        // A photo got another date, and one arrived.
        await server.set(Self.december, [photo("new"), photo("d1")])
        await server.set(
            Self.november, [photo("d2", Self.november), photo("n1", Self.november), photo("n2", Self.november)])
        await store.reload([Self.december, Self.november])
        check(store, all)
        #expect(store.bucket(containing: "d2")?.id == Self.november)
        #expect(store.asset("new")?.id == "new")

        let relaunched = self.store(server, cache)
        await relaunched.loadAll()
        check(relaunched, all)
        await relaunched.invalidate()
        #expect(relaunched.asset("n1") == nil)
    }
}

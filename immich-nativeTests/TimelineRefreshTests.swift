import Foundation
import Testing
@testable import immich_native

@MainActor
struct TimelineRefreshTests {
    private static let december = "2024-12-01", november = "2024-11-01"

    actor Server: TimelineSource {
        var months: [String: [Asset]]
        var failingLists = 0
        var failingMonths = 0
        private(set) var requested: [String] = []
        var monthRequests: Int { requested.count }
        private var gate: CheckedContinuation<Void, Never>?
        private var holdsNextMonth = false

        init(_ months: [String: [Asset]]) { self.months = months }

        func set(_ month: String, _ assets: [Asset]) { months[month] = assets }
        func fail(lists: Int = 0, months: Int = 0) { failingLists = lists; failingMonths = months }
        func holdNextMonth() { holdsNextMonth = true }
        var isHolding: Bool { gate != nil }
        func release() { gate?.resume(); gate = nil }

        func timelineMonths(trashed: Bool) async throws -> [TimeBucketDTO] {
            if failingLists > 0 { failingLists -= 1; throw ImmichError.offline }
            let list = months.map { ["timeBucket": $0.key, "count": $0.value.count] as [String: Any] }
            return try JSONDecoder().decode([TimeBucketDTO].self, from: JSONSerialization.data(withJSONObject: list))
        }

        func timelineAssets(in month: String, trashed: Bool) async throws -> [Asset] {
            requested.append(month)
            if failingMonths > 0 { failingMonths -= 1; throw ImmichError.offline }
            let assets = months[month] ?? []
            if holdsNextMonth {
                holdsNextMonth = false
                await withCheckedContinuation { gate = $0 }
            }
            return assets
        }
    }

    private func photo(_ id: String, _ month: String = december) -> Asset {
        Asset(
            id: id, fileCreatedAt: ImmichCoding.parseDate(month)!.addingTimeInterval(86_400), localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }

    private func store(_ server: Server, cache: BucketDiskCache? = nil, retries: Int = 0) -> TimelineStore {
        TimelineStore(
            source: server, cache: cache ?? newCache(), retryDelays: Array(repeating: .milliseconds(5), count: retries))
    }

    private func newCache() -> BucketDiskCache {
        BucketDiskCache(server: URL(string: "http://\(UUID().uuidString).test")!, name: "main")
    }

    private func ids(_ store: TimelineStore) -> [String] { store.loadedAssets.map(\.id) }

    @Test func aFailedCheckIsRetried() async {
        let server = Server([Self.december: [photo("a")]])
        let store = store(server, retries: 3)
        await server.fail(lists: 2, months: 1)
        #expect(await store.refresh())
        #expect(ids(store) == ["a"])
        #expect(store.error == nil)
    }

    @Test func photosStayUntilTheNewOnesArrive() async {
        let server = Server([Self.december: [photo("a")], Self.november: [photo("n", Self.november)]])
        let store = store(server)
        await store.refresh()
        await server.set(Self.december, [photo("b"), photo("a")])
        await server.fail(months: 1)
        #expect(await store.refresh() == false)
        #expect(ids(store) == ["a", "n"])
        #expect(store.buckets.first?.count == 1)
        // The count is known by now; the month still has to load.
        #expect(await store.refresh())
        #expect(ids(store) == ["b", "a", "n"])
        #expect(store.buckets.first?.count == 2)
    }

    @Test func swappedPhotosShowWhenTheNewestMonthReloads() async {
        let server = Server([Self.december: [photo("a")]])
        let store = store(server)
        await store.refresh()
        await server.set(Self.december, [photo("b")])
        await store.refresh()
        #expect(ids(store) == ["a"])
        await store.refresh(reloadNewest: true)
        #expect(ids(store) == ["b"])
    }

    @Test func nothingNewChangesNothing() async {
        let server = Server([Self.december: [photo("a")], Self.november: [photo("n", Self.november)]])
        let store = store(server)
        await store.refresh()
        let revision = store.revision, requests = await server.monthRequests
        await store.refresh()
        #expect(await server.monthRequests == requests)
        await store.refresh(reloadNewest: true)
        #expect(await server.monthRequests == requests + 1)
        #expect(store.revision == revision)
    }

    @Test func launchShowsSavedPhotosWhileTheServerIsAway() async {
        let server = Server([Self.december: [photo("a")]])
        let cache = newCache()
        defer { try? FileManager.default.removeItem(at: cache.dir) }
        await store(server, cache: cache).refresh()
        await cache.finishSaving()
        await server.set(Self.december, [photo("b"), photo("a")])
        await server.fail(months: 1)
        let relaunched = store(server, cache: cache)
        #expect(await relaunched.refresh(reloadNewest: true) == false)
        #expect(ids(relaunched) == ["a"])
        #expect(await relaunched.refresh())
        #expect(ids(relaunched) == ["b", "a"])
    }

    @Test func aDeletedPhotoDoesNotComeBackFromAnEarlierRequest() async throws {
        let server = Server([Self.december: [photo("a"), photo("b")]])
        let store = store(server)
        await store.refresh()
        await server.holdNextMonth()
        let refresh = Task { await store.refresh(reloadNewest: true) }
        while await !server.isHolding { try await Task.sleep(for: .milliseconds(2)) }

        store.remove(["a"])
        await store.whileEditing {
            await server.release()
            try? await Task.sleep(for: .milliseconds(20))
            #expect(ids(store) == ["b"])
            await server.set(Self.december, [photo("b")])
        }
        _ = await refresh.value
        await store.refresh()
        #expect(ids(store) == ["b"])
        #expect(store.buckets.first?.count == 1)
    }

    @Test func undoAfterTheMonthEmptiedKeepsItRefreshing() async {
        let server = Server([Self.december: [photo("a")], Self.november: [photo("n", Self.november)]])
        let store = store(server)
        await store.refresh()
        let snapshot = store.remove(["a"])
        await server.set(Self.december, [])
        await store.refresh()
        #expect(ids(store) == ["n"])
        await server.set(Self.december, [photo("a")])
        store.rollback(snapshot)
        await server.set(Self.december, [photo("b"), photo("a")])
        await store.refresh()
        #expect(ids(store) == ["b", "a", "n"])
    }
}

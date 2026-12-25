import Foundation
import Testing
@testable import immich_native

@MainActor struct DaydreamStoreTests {
    @Test func finishedDaysPickHistoryAndLibraryEditsSurviveOpeningAgain() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = CameraPhotoStoreTests.Server()
        let camera = CameraPhotoStore(file: file, rest: .zero) { try await server.search($0) }
        var assets: [Asset] = []
        for i in 0..<6 {
            for j in 0..<2 {
                let time = LocalClock.date(year: 2010 + i).addingTimeInterval(Double(300 + i * 95) * 60)
                assets.append(
                    Asset(
                        id: "\(i)-\(j)", fileCreatedAt: time, localOffsetHours: 0, isImage: true, ratio: 1,
                        isFavorite: j == 0, isTrashed: false))
            }
        }
        await server.upload(assets.map(\.id))
        let entries = assets.prefix(8).enumerated().map { i, asset in
            PersonAsset(asset: asset, otherNamedPersonIDs: i < 6 ? ["b"] : ["b", "c"])
        }
        let now = LocalClock.date(year: 2026).addingTimeInterval(43_200)
        var anchors: [String] = []
        let store = DaydreamStore(
            defaults: defaults,
            loadPeople: { id in
                anchors.append(id)
                return entries
            }, check: { _ in false })
        store.configure(account: suite, camera: camera)
        store.updateLibrary(assets, removed: [], favorites: [:], complete: true)
        #expect(await server.requests.isEmpty)
        await store.ensureToday(now: now)
        #expect(store.photos.map(\.id) == (0..<6).map { "\($0)-0" })
        #expect(store.spellAvailability?.isAvailable == true)
        await store.makeAnother(now: now)
        #expect(store.photos.map(\.id) == (0..<6).map { "\($0)-1" })

        let with = PersonTimeline.Together(ids: ["a", "b"])
        await store.select(with, now: now)
        #expect(store.photos.count == 4)
        let only = PersonTimeline.Together(ids: ["a", "b"], only: true)
        await store.select(only, now: now)
        #expect(store.photos.count == 3)
        #expect(store.pick == only && store.spellAvailability?.isAvailable == true)
        let before = store.photos.map(\.id)
        await store.select(.init(ids: ["a", "unknown"]), now: now)
        #expect(store.pick == only && store.photos.map(\.id) == before)
        #expect(store.error != nil)
        #expect(anchors == ["a", "a", "a"])

        let restored = DaydreamStore(
            defaults: defaults,
            loadPeople: { _ in
                Issue.record("A finished day needs no people search")
                return []
            },
            check: { _ in
                Issue.record("A finished day needs no classification")
                return false
            })
        restored.configure(account: suite, camera: camera)
        restored.updateLibrary(assets, removed: [], favorites: [:], complete: true)
        await restored.ensureToday(now: now)
        #expect(restored.photos.map(\.id) == before && restored.pick == only)
        #expect(await server.requests.count == 4)
        restored.updateLibrary(assets, removed: [before[1]], favorites: [before[0]: false], complete: true)
        await restored.ensureToday(now: now)
        #expect(restored.photos.map(\.id) == [before[0], before[2]])
        #expect(restored.photos.first?.isFavorite == false)
        restored.configure(account: suite + "-other", camera: camera)
        #expect(restored.photos.isEmpty && restored.pick.isEmpty)
    }

    @Test func thePageGetsADayWhenTheTileCancelsItsOwn() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = CameraPhotoStoreTests.Server()
        let camera = CameraPhotoStore(file: file, rest: .zero) { try await server.search($0) }
        let assets = (0..<6).map { i in
            Asset(
                id: "\(i)",
                fileCreatedAt: LocalClock.date(year: 2010 + i).addingTimeInterval(Double(300 + i * 95) * 60),
                localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
        }
        await server.upload(assets.map(\.id))
        let store = DaydreamStore(defaults: defaults, loadPeople: { _ in [] }, check: { _ in false })
        store.configure(account: suite, camera: camera)
        #expect(!store.isReady)
        store.updateLibrary(assets, removed: [], favorites: [:], complete: true)
        let now = LocalClock.date(year: 2026).addingTimeInterval(43_200)
        let tile = Task { await store.ensureToday(now: now) }
        while await server.requests.isEmpty { await Task.yield() }
        let page = Task { await store.ensureToday(now: now) }
        await Task.yield()
        tile.cancel()
        await page.value
        #expect(store.isReady && store.photos.count == 6 && store.error == nil)
    }
}

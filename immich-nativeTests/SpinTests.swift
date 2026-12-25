import Foundation
import Testing
import UIKit
@testable import immich_native

private let today = LocalClock.date(year: 2026, month: 12, day: 23)
nonisolated private let paper = SpinRules.Classification(isPaper: true, isPreferred: false)
private let preferred = SpinRules.Classification(isPaper: false, isPreferred: true)

private func asset(
    _ id: String, day: Int, hour: Int = 12, offset: Double = 0,
    photo: Bool = true, favorite: Bool = false, trashed: Bool = false
) -> Asset {
    let date = LocalClock.dateFromDayKey(day).addingTimeInterval(Double(hour) * 3600)
    return Asset(
        id: id, fileCreatedAt: date, localOffsetHours: offset,
        isImage: photo, ratio: 1, isFavorite: favorite, isTrashed: trashed)
}

private func photos(on day: Int, count: Int = 4) -> [Asset] {
    (0..<count).map { asset("\(day)-\($0)", day: day, hour: $0) }
}

struct SpinRulesTests {
    @Test func dayUsesItsMostCommonCityAndPrefersAPhotosThumbhash() throws {
        var video = asset("video", day: 20240101, hour: 20, photo: false)
        video.city = "Boston"
        video.thumbhash = "video-hash"
        var first = asset("first", day: 20240101, hour: 14)
        first.city = "Banff"
        first.thumbhash = "photo-hash"
        var second = asset("second", day: 20240101, hour: 10)
        second.city = " Banff "
        var unknown = asset("unknown", day: 20240102)
        unknown.city = " "
        let library = SpinRules.Library(assets: [video, first, second, unknown])
        let day = try #require(library.day(20240101))
        #expect(day.city == "Banff")
        #expect(day.thumbhash == "photo-hash")
        #expect(day.excluding([second.id])?.city == "Boston")
        #expect(library.day(20240102)?.city == nil)
    }

    @Test func countsVideosOnlyWhenTheDayHasNoPhotos() throws {
        let clips = (0..<2).map { asset("clip-\($0)", day: 20240102, hour: $0, photo: false) }
        let library = SpinRules.Library(
            assets: [asset("photo", day: 20240101), asset("video", day: 20240101, photo: false)] + clips)
        #expect(SpellSubtitle.spinCount(try #require(library.day(20240101))) == "1 photo")
        #expect(SpellSubtitle.spinCount(try #require(library.day(20240102))) == "2 videos")
        #expect(SpellSubtitle.spinCount(try #require(library.day(20240102)?.excluding([clips[0].id]))) == "1 video")
    }

    @Test func groupsByWallClockAndCountsOnlyLiveAssets() throws {
        let localTomorrow = asset("offset", day: 20240101, hour: 23, offset: 2)
        let trash = asset("trash", day: 20240102, favorite: true, trashed: true)
        let removed = asset("removed", day: 20240101)
        let assets = photos(on: 20230101, count: 18) + [localTomorrow, trash, removed]
        let library = SpinRules.Library(assets: assets, removed: [removed.id])
        #expect(library.assetCount == 19)
        #expect(!library.isAvailable)
        #expect(library.days.map(\.dayKey) == [20230101, 20240102])
        let day = try #require(library.day(20240102))
        #expect(day.assets == [localTomorrow])
        #expect(!day.isWorthLandingOn)
        #expect(SpinRules.Library(assets: assets).isAvailable)
        let oneDay = SpinRules.Library(assets: [localTomorrow])
        var rng = SeededGenerator(seed: 1)
        #expect(!oneDay.isAvailable)
        #expect(oneDay.pick(today: today, history: [day.dayKey], using: &rng)?.dayKey == day.dayKey)
    }

    @Test func onlyFourPhotosOrAFavoriteMakeADayWorthy() throws {
        let video = asset("video", day: 20240102, photo: false)
        let favorite = asset("favorite", day: 20240103, photo: false, favorite: true)
        let assets = photos(on: 20240101) + photos(on: 20240102, count: 3) + [video, favorite]
        let library = SpinRules.Library(assets: assets)
        #expect(library.days.filter(\.isWorthLandingOn).map(\.dayKey) == [20240101, 20240103])
        #expect(library.day(20240102)?.photoCount == 3)
        let withOverride = SpinRules.Library(assets: assets, favorites: [video.id: true])
        #expect(withOverride.day(20240102)?.isWorthLandingOn == true)
    }

    @Test func appliesTheCutoffAndRelaxesLimitsInOrder() {
        let oldWorthy = 20261202
        let oldOrdinary = 20261201
        let recentWorthy = 20261203
        let library = SpinRules.Library(
            assets: photos(on: oldWorthy) + photos(on: oldOrdinary, count: 1) + photos(on: recentWorthy, count: 15)
        )
        var rng = SeededGenerator(seed: 7)
        #expect(library.pick(today: today, history: [oldWorthy], using: &rng)?.dayKey == oldWorthy)
        #expect(library.pick(today: today, history: [], excluding: [oldWorthy], using: &rng)?.dayKey == oldOrdinary)
        #expect(
            library.pick(today: today, history: [], excluding: [oldWorthy, oldOrdinary], using: &rng)?.dayKey
                == recentWorthy)
        #expect(
            library.pick(today: today, history: [], excluding: [oldWorthy, oldOrdinary, recentWorthy], using: &rng)
                == nil)

        let anotherWorthy = 20261130
        let twoWorthy = SpinRules.Library(assets: library.days.flatMap(\.assets) + photos(on: anotherWorthy))
        #expect(
            twoWorthy.pick(today: today, history: [oldWorthy], excluding: [anotherWorthy], using: &rng)?.dayKey
                == oldWorthy)
    }

    @Test func keepsAtLeastHalfOfQualifyingDaysAndDrawsReproducibly() {
        let keys = Array(20240101...20240105)
        let library = SpinRules.Library(assets: keys.flatMap { photos(on: $0) })
        let history = [20200101] + Array(keys.reversed())
        var a = SeededGenerator(seed: 12)
        var b = SeededGenerator(seed: 12)
        let first = (0..<64).compactMap { _ in library.pick(today: today, history: history, using: &a)?.dayKey }
        let second = (0..<64).compactMap { _ in library.pick(today: today, history: history, using: &b)?.dayKey }
        #expect(first == second)
        #expect(Set(first) == Set(keys.prefix(3)))
        let recorded = SpinRules.recording(15, in: Array(1...35))
        #expect(recorded.first == 15)
        #expect(recorded.count == 30)
        #expect(Set(recorded).count == 30)
    }

    @Test func samplesFavoritesAndSpreadsTheRestAcrossTheDay() throws {
        let key = 20241201
        let ordinary = photos(on: key, count: 13)
        let favorites = [
            asset("first favorite", day: key, hour: 19, favorite: true),
            asset("second favorite", day: key, hour: 15, favorite: true),
        ]
        let video = asset("favorite video", day: key, hour: 23, photo: false, favorite: true)
        let day = try #require(SpinRules.Library(assets: ordinary + favorites + [video]).days.first)
        #expect(day.candidates.count == 8)
        #expect(Array(day.candidates.prefix(2)) == favorites)
        #expect(day.candidates[2] == ordinary.last)
        #expect(day.candidates.last == ordinary.first)
        #expect(day.candidates.allSatisfy { $0.isImage })
        let videoDay = try #require(
            SpinRules.Library(assets: [video, asset("other", day: key, photo: false)]).days.first)
        #expect(videoDay.candidates == [video])

        let manyFavorites = ordinary.map { photo in
            var favorite = photo
            favorite.isFavorite = true
            return favorite
        }
        let favoritesOnly = try #require(SpinRules.Library(assets: manyFavorites).days.first)
        #expect(favoritesOnly.candidates.count == 8)
        #expect(favoritesOnly.candidates.allSatisfy { $0.isFavorite })
    }

    @Test func ranksNonPaperFavoritesFirstThenPreferredThenOrdinary() {
        let ordinary = asset("ordinary", day: 20241201)
        let scene = asset("scene", day: 20241201)
        let favorite = asset("favorite", day: 20241201, favorite: true)
        #expect(SpinRules.preferredIndex(in: [(ordinary, .unknown), (scene, preferred), (favorite, .unknown)]) == 2)
        #expect(SpinRules.preferredIndex(in: [(ordinary, .unknown), (scene, preferred), (favorite, paper)]) == 1)
        #expect(SpinRules.preferredIndex(in: [(ordinary, .unknown), (scene, .unknown), (favorite, paper)]) == 0)
        #expect(SpinRules.preferredIndex(in: [(ordinary, paper), (favorite, paper)]) == nil)
    }

    @Test func recognizesEachVisionLabelAndAppliesTheConfidenceThreshold() {
        for label in [
            "document", "receipt", "screenshot", "printed_page", "handwriting", "whiteboard", "diagram", "map", "book",
        ] {
            #expect(SpinPhotoClassifier.classification(for: [(label, 0.30)]) == paper)
            #expect(SpinPhotoClassifier.classification(for: [(label, 0.29)]) == .unknown)
        }
        for label in [
            "people", "adult", "child", "outdoor", "sky", "mountain", "beach", "forest", "ocean", "sunset_sunrise",
        ] {
            #expect(SpinPhotoClassifier.classification(for: [(label, 0.30)]) == preferred)
            #expect(SpinPhotoClassifier.classification(for: [(label, 0.29)]) == .unknown)
        }
        #expect(SpinPhotoClassifier.classification(for: [("unrelated", 1.0)]) == .unknown)
    }
}

private enum FixtureError: Error { case failed }

@MainActor struct SpinStoreTests {
    private let server = URL(string: "https://spin.example")!
    private let otherServer = URL(string: "https://other-spin.example")!
    private let suite = "SpinStoreTests-\(UUID())"

    private func pipeline(failing: Bool = false) -> ImagePipeline {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) {
            _ in
        }
        return ImagePipeline(cacheName: suite, thumbnailPath: { "/assets/\($0)/thumbnail" }) { _, _ in
            if failing { throw FixtureError.failed }
            return image
        }
    }

    private func firstLanding(_ store: SpinStore) async throws -> SpinStore.Landing {
        if let current = store.current { return current }
        return try #require(await store.spin())
    }

    @Test func allPaperLandsOnTheSixthDayWithoutRepeatingOne() async throws {
        let keys = Array(20240101...20240107)
        let assets = keys.flatMap { key in
            (0..<3).map { asset("\(key)-\($0)", day: key, photo: false, favorite: $0 == 0) }
        }
        let library = SpinRules.Library(assets: assets)
        var rng = SeededGenerator(seed: 19)
        var tried: Set<Int> = []
        var last: Int?
        for _ in 0..<6 {
            let day = try #require(library.pick(today: today, history: [], excluding: tried, using: &rng))
            last = day.dayKey
            tried.insert(day.dayKey)
        }
        #expect(tried.count == 6)

        let defaults = try #require(UserDefaults(suiteName: suite))
        let pipeline = pipeline()
        let store = SpinStore(
            server: server, pipeline: pipeline, defaults: defaults, check: { _ in paper },
            seed: 19, wait: .seconds(10), now: { today })
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(assets).value
        let landing = try await firstLanding(store)
        #expect(landing.day.dayKey == last)
        #expect(landing.photo.isVideo)
        #expect(landing.image != nil)
    }

    @Test(arguments: [false, true])
    func failedCheckOrThumbnailStillLandsOnAFavorite(thumbnailFails: Bool) async throws {
        let favorites = [asset("favorite", day: 20240101, favorite: true)]
        let assets = photos(on: 20240101, count: 19) + favorites
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = SpinStore(
            server: server, pipeline: pipeline(failing: thumbnailFails), defaults: defaults,
            check: { _ in throw FixtureError.failed }, wait: .seconds(10), now: { today })
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(assets).value
        let landing = try await firstLanding(store)
        #expect(landing.photo == favorites[0])
        #expect((landing.image == nil) == thumbnailFails)
    }

    @Test func aSlowCheckCannotHoldTheNextSpinAndRemovedCoversAreReplaced() async throws {
        let assets = [20240101, 20240102].flatMap { day in
            (0..<11).map { asset("\(day)-\($0)", day: day, photo: false, favorite: $0 == 0) }
        }
        let defaults = try #require(UserDefaults(suiteName: suite))
        let gate = CheckGate()
        let store = SpinStore(
            server: server, pipeline: pipeline(), defaults: defaults,
            check: { _ in await gate.check() }, now: { today })
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(30))
            await gate.release()
        }
        defer {
            watchdog.cancel()
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(assets).value
        let initial = try await firstLanding(store)
        #expect(initial.image != nil)
        #expect(store.next == nil)
        let landing = try #require(await store.spin())
        #expect(await gate.isOpen == false)
        await gate.release()
        #expect(landing.day.dayKey != initial.day.dayKey)
        #expect(landing.photo.isFavorite)
        #expect(store.current?.photo == landing.photo)
        let update = store.updateLibrary(assets, removed: [landing.photo.id])
        #expect(store.current == nil)
        await update.value
        let replacement = try await firstLanding(store)
        #expect(replacement.photo != landing.photo)
        #expect(!replacement.day.assets.contains(landing.photo))
        await store.updateLibrary([replacement.photo]).value
        #expect(!store.isAvailable)
        #expect(await store.spin()?.photo == replacement.photo)
    }

    @Test func landingsPersistPerServer() async throws {
        let assets = photos(on: 20240101, count: 10) + photos(on: 20240102, count: 10)
        let defaults = try #require(UserDefaults(suiteName: suite))
        let pipeline = pipeline()
        let launch: (URL) -> SpinStore = { url in
            SpinStore(
                server: url, pipeline: pipeline, defaults: defaults, check: { _ in .unknown },
                seed: 42, wait: .seconds(10), now: { today })
        }
        let first = launch(server)
        let second = launch(otherServer)
        defer {
            first.stop()
            second.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await first.updateLibrary(assets).value
        let firstDay = try await firstLanding(first).day.dayKey
        await second.updateLibrary(assets).value
        let independentDay = try await firstLanding(second).day.dayKey
        #expect(independentDay == firstDay)

        // The next launch opens on the last photo, before its library has loaded.
        let restarted = launch(server)
        defer { restarted.stop() }
        #expect(restarted.current == nil && restarted.lastPhoto?.dayKey == firstDay)
        #expect(restarted.lastPhoto?.id == first.current?.photo.id)
        await restarted.updateLibrary(assets).value
        let nextDay = try await firstLanding(restarted).day.dayKey
        #expect(nextDay != firstDay)

        let last = try #require(restarted.current?.photo.id)
        let removing = restarted.updateLibrary(assets, removed: [last])
        #expect(launch(server).lastPhoto == nil)  // a removed photo doesn't come back at the next launch
        await removing.value
    }
}

/// Deliberately ignores cancellation until the test releases it.
private actor CheckGate {
    private(set) var isOpen = false
    private var first = true
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func check() async -> SpinRules.Classification {
        if first {
            first = false
            return .unknown
        }
        if !isOpen { await withCheckedContinuation { waiters.append($0) } }
        return paper
    }

    func release() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}

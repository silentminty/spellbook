import Foundation
import Testing
@testable import immich_native

@MainActor
struct LibraryIndexTests {
    private typealias Server = TimelineRefreshTests.Server
    private static let december = "2024-12-01", november = "2024-11-01", october = "2024-10-01"

    /// Time stands still until the test moves it.
    private final class Clock {
        private(set) var now = Duration.zero
        private var sleepers: [(until: Duration, wake: CheckedContinuation<Void, any Error>)] = []

        var timer: LibraryIndex.Timer {
            .init(
                now: { self.now },
                sleep: { delay in
                    try await withCheckedThrowingContinuation { self.sleepers.append((self.now + delay, $0)) }
                })
        }

        /// When the wait that was started last ends. Earlier ones were replaced by it.
        var nextRebuild: Duration? { sleepers.last?.until }

        func move(to time: Duration) {
            now = time
            for sleeper in sleepers where sleeper.until <= time { sleeper.wake.resume() }
            sleepers.removeAll { $0.until <= time }
        }

        /// Ends the waits that are left.
        func stop() { move(to: .seconds(1_000_000)) }
    }

    @MainActor private final class Setup {
        let server: Server
        let cache = BucketDiskCache(server: URL(string: "http://\(UUID().uuidString).test")!, name: "main")
        let clock = Clock()
        let suite = UUID().uuidString
        let timeline: TimelineStore
        let library: LibraryIndex

        init(_ months: [String: [Asset]]) {
            server = Server(months)
            timeline = TimelineStore(source: server, cache: cache, retryDelays: [])
            library = LibraryIndex(
                timeline: timeline, client: ImmichClient(server: URL(string: "http://immich.local")!, apiKey: "test"),
                defaults: UserDefaults(suiteName: suite)!, timer: clock.timer)
        }

        var ids: [String] { library.assets.map(\.id) }

        func load() async throws {
            library.ensureLoaded()
            try await LibraryIndexTests.until { self.library.state == .ready }
        }

        func add(_ asset: Asset, to month: String = december) async {
            await server.set(month, [asset] + (await server.months[month] ?? []))
            await timeline.refresh()
        }

        func cleanUp() {
            library.cancel()
            clock.stop()
            try? FileManager.default.removeItem(at: cache.dir)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    private struct TimedOut: Error {}

    fileprivate static func until(_ condition: @MainActor () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < limit else { throw TimedOut() }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private static func photo(_ id: String, _ month: String = december, hour: Double = 12) -> Asset {
        Asset(
            id: id, fileCreatedAt: ImmichCoding.parseDate(month)!.addingTimeInterval(86_400 + hour * 3_600),
            localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }

    private func threeMonths() -> Setup {
        Setup([
            Self.december: [Self.photo("d1", hour: 9), Self.photo("d2", hour: 10)],
            Self.november: [Self.photo("n", Self.november)],
            Self.october: [Self.photo("o", Self.october)],
        ])
    }

    // MARK: Following

    @Test func theFirstLoadIsOneSortedRebuildWithEveryMonth() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        #expect(setup.library.revision == 0)
        try await setup.load()
        #expect(setup.ids == ["d2", "d1", "n", "o"])
        #expect(setup.library.revision == 1)
        #expect(setup.library.hasFreshCompleteTimeline)
        #expect(setup.clock.nextRebuild == nil)
    }

    @Test func nothingIsLoadedUntilSomeoneAsks() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        await setup.timeline.refresh()
        try await Task.sleep(for: .milliseconds(20))
        #expect(setup.library.state == .idle)
        #expect(setup.clock.nextRebuild == nil)
    }

    @Test func aRebuildWaitsUntilTheTimelineIsQuiet() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        for second in 0..<3 {
            setup.clock.move(to: .seconds(second))
            await setup.add(Self.photo("new\(second)", hour: 13 + Double(second)))
            try await Self.until { setup.clock.nextRebuild == .seconds(second + 2) }
        }
        #expect(setup.library.revision == 1)
        #expect(!setup.library.hasFreshCompleteTimeline)
        setup.clock.move(to: .seconds(4))
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.library.revision == 2)
        #expect(setup.ids == ["new2", "new1", "new0", "d2", "d1", "n", "o"])
    }

    @Test func aLongBatchDoesNotWaitLongerThanTenSeconds() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        for second in 0..<10 {
            setup.clock.move(to: .seconds(second))
            await setup.add(Self.photo("new\(second)"))
            try await Self.until { setup.clock.nextRebuild == .seconds(min(10, second + 2)) }
        }
        setup.clock.move(to: .seconds(10))
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.library.revision == 2)
        #expect(setup.ids.count == 14)

        // The next batch starts counting from its own first change.
        setup.clock.move(to: .seconds(60))
        await setup.add(Self.photo("later"))
        try await Self.until { setup.clock.nextRebuild == .seconds(62) }
    }

    @Test func aPageThatNeedsTheLibraryGetsTheRebuildAtOnce() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        setup.library.catchUp()
        await setup.add(Self.photo("new"))
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.library.catchUp()
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.clock.now == .zero)
        #expect(setup.library.revision == 2)
        // The wait that was running does nothing anymore.
        setup.clock.move(to: .seconds(2))
        try await Task.sleep(for: .milliseconds(20))
        #expect(setup.library.revision == 2)
    }

    @Test func signingOutEndsTheWait() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        await setup.add(Self.photo("new"))
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.library.cancel()
        setup.clock.move(to: .seconds(2))
        await setup.add(Self.photo("newer"))
        setup.library.catchUp()
        try await Task.sleep(for: .milliseconds(20))
        #expect(setup.library.revision == 1)
        #expect(!setup.ids.contains("new"))
        #expect(setup.clock.nextRebuild == nil)
    }

    // MARK: Same photos

    @Test func theSamePhotosDoNotRaiseTheRevision() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        // Undone before a rebuild: the library had the photo all along.
        let snapshot = setup.timeline.remove(["n"])
        setup.timeline.rollback(snapshot)
        #expect(!setup.library.hasFreshCompleteTimeline)
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.clock.move(to: .seconds(2))
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.library.revision == 1)
        #expect(setup.ids == ["d2", "d1", "n", "o"])
    }

    @Test func checkingWithoutNewsChangesNothing() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        await setup.timeline.refresh(reloadNewest: true)
        try await Self.until { setup.timeline.hasCompleteSnapshot }
        #expect(setup.library.hasFreshCompleteTimeline)
        #expect(setup.library.revision == 1)
    }

    // MARK: Hearts and removals

    @Test func heartsAndRemovalsDoNotStartARebuild() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        setup.timeline.updateAsset("d1") { $0.isFavorite = true }
        setup.timeline.remove(["n"])
        try await Task.sleep(for: .milliseconds(20))
        #expect(setup.clock.nextRebuild == nil)
        #expect(setup.library.hasFreshCompleteTimeline)
        #expect(setup.ids == ["d2", "d1", "n", "o"])

        await setup.library.takeInEdits()
        #expect(setup.ids == ["d2", "d1", "o"])
        #expect(setup.library.assets[1].isFavorite)
        // Everyone laid them over the photos already.
        #expect(setup.library.revision == 1)
        #expect(setup.library.hasFreshCompleteTimeline)
    }

    @Test func theNextRebuildTakesInHeartsAndRemovals() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        setup.timeline.updateAsset("n") { $0.isFavorite = true }
        setup.timeline.remove(["o"])
        await setup.add(Self.photo("new"))
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.clock.move(to: .seconds(2))
        try await Self.until { setup.library.revision == 2 }
        #expect(setup.library.assets.first { $0.id == "n" }?.isFavorite == true)
    }

    @Test func undoBringsBackAPhotoTheLibraryIsAlreadyWithout() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        let snapshot = setup.timeline.remove(["n"])
        await setup.library.takeInEdits()
        #expect(!setup.ids.contains("n"))
        setup.timeline.rollback(snapshot)
        // Without the photo, the library must not pass for complete.
        #expect(!setup.library.hasFreshCompleteTimeline)
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.clock.move(to: .seconds(2))
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.ids == ["d2", "d1", "n", "o"])
        #expect(setup.library.revision == 2)
    }

    // MARK: Missing months

    @Test func anIncompleteLibraryIsCompletedAtOnce() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        await setup.server.fail(lists: 1)
        try await setup.load()
        #expect(setup.library.assets.isEmpty)
        #expect(!setup.library.hasFreshCompleteTimeline)
        // Back online. Only the newest months load with the list; the index gets the rest.
        await setup.timeline.refresh()
        try await Self.until { setup.clock.nextRebuild == .seconds(2) }
        setup.clock.move(to: .seconds(2))
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.ids == ["d2", "d1", "n", "o"])
    }

    @Test func tryAgainLoadsWhatFailed() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        await setup.server.fail(lists: 1)
        try await setup.load()
        setup.library.ensureLoaded()
        try await Self.until { setup.library.hasFreshCompleteTimeline }
        #expect(setup.clock.now == .zero)
        #expect(setup.ids.count == 4)
    }

    @Test func savedMonthsAreTheLibraryWhileOffline() async throws {
        let setup = threeMonths()
        defer { setup.cleanUp() }
        try await setup.load()
        await setup.timeline.finishSaving()
        await setup.server.fail(lists: 1)
        let relaunched = TimelineStore(source: setup.server, cache: setup.cache, retryDelays: [])
        let library = LibraryIndex(
            timeline: relaunched, client: ImmichClient(server: URL(string: "http://immich.local")!, apiKey: "test"),
            defaults: UserDefaults(suiteName: setup.suite)!, timer: setup.clock.timer)
        library.ensureLoaded()
        try await Self.until { library.state == .ready }
        #expect(library.assets.map(\.id) == ["d2", "d1", "n", "o"])
        // Nothing may pass for deleted before the server has been heard.
        #expect(!library.hasFreshCompleteTimeline)
        await relaunched.refresh()
        try await Self.until { library.hasFreshCompleteTimeline }
        #expect(library.revision == 1)
        library.cancel()
    }
}

struct RebuildTimingTests {
    @Test func waitsTwoSecondsButNeverPastTheTenth() {
        func delay(_ first: Double, _ now: Double) -> Duration {
            RebuildTiming.delay(firstChange: .seconds(first), now: .seconds(now))
        }
        #expect(delay(5, 5) == .seconds(2))
        #expect(delay(5, 13) == .seconds(2))
        #expect(delay(5, 14.5) == .seconds(0.5))
        #expect(delay(5, 40) == .zero)
    }
}

struct LibraryOrderTests {
    /// Photos around the clock, across time zones, with ties, videos, places, hearts and trash.
    private func library(_ count: Int = 3_000) -> [Asset] {
        var rng = SeededGenerator(seed: 11)
        let start = LocalClock.date(year: 1999, month: 11, day: 20)
        return (0..<count).map { index in
            let date = start.addingTimeInterval(Double(Int.random(in: 0..<900 * 1_440, using: &rng)) * 60)
            var asset = Asset(
                id: "p\(index)", fileCreatedAt: date,
                localOffsetHours: [0, 0, 5.75, -10, 13][Int.random(in: 0..<5, using: &rng)],
                isImage: index % 9 != 0, ratio: 1, isFavorite: index % 13 == 0, isTrashed: index % 50 == 0)
            if index % 3 == 0 {
                asset.latitude = Double.random(in: -60...60, using: &rng)
                asset.longitude = Double.random(in: -170...170, using: &rng)
            }
            if index % 7 == 0 { asset.livePhotoVideoId = "v\(index)" }
            return asset
        }
    }

    @Test func monthsBecomeOneSortedList() {
        let assets = library()
        let months = Dictionary(grouping: assets) { LocalClock.monthKey($0.localDate) }.sorted { $0.key > $1.key }.map(
            \.value)
        let expected = assets.sorted(by: ByHeart.newestFirst)
        #expect(LibraryOrder.newestFirst(months) == expected)
        // Also when the server put photos in another month.
        #expect(LibraryOrder.newestFirst([Array(assets.prefix(100)), Array(assets.dropFirst(100))]) == expected)
        #expect(LibraryOrder.newestFirst([]).isEmpty)
        #expect(LibraryOrder.isNewestFirst(expected))
        #expect(!LibraryOrder.isNewestFirst(assets))
    }

    @Test func daysAreSplitLikeTheCalendarSplitsThem() {
        let assets = library()
        let days = LibraryOrder.days(assets.sorted(by: ByHeart.newestFirst))
        let expected = Dictionary(grouping: assets) { LocalClock.dayKey($0.localDate) }
        #expect(days.map(\.key) == expected.keys.sorted(by: >))
        #expect(days.allSatisfy { Set($0.assets.map(\.id)) == Set(expected[$0.key]!.map(\.id)) })
        #expect(
            LibraryOrder.days(assets).allSatisfy { day in
                day.assets.allSatisfy { LocalClock.dayKey($0.localDate) == day.key }
            })
        #expect(LibraryOrder.days([]).isEmpty)
    }

    @Test func editsAreLaidOverThePhotos() {
        let assets = Array(library().prefix(20))
        #expect(LibraryOrder.applying(removed: [], favorites: [:], to: assets) == assets)
        let shown = LibraryOrder.applying(removed: ["p1"], favorites: ["p0": false, "p2": true], to: assets)
        #expect(shown.map(\.id) == assets.map(\.id).filter { $0 != "p1" })
        #expect(!shown[0].isFavorite)
        #expect(shown[1].isFavorite)
    }

    /// Being given a sorted library must not change what the spells find.
    @Test func theSpellsFindTheSameInASortedLibrary() async {
        let assets = library()
        let sorted = assets.sorted(by: ByHeart.newestFirst)
        let today = LocalClock.date(year: 2002, month: 3, day: 14)

        let trips = await TripSuggestions.prepare(sorted)
        let inTime = assets.filter { !$0.isTrashed }.sorted(by: TripSuggestions.chronological)
        #expect(trips.byDay == Dictionary(grouping: inTime) { LocalClock.dayKey($0.localDate) })
        let shuffled = await TripSuggestions.prepare(assets)
        #expect(shuffled.byDay == trips.byDay)
        #expect(shuffled.usual == trips.usual)
        #expect(shuffled.planeCandidates == trips.planeCandidates)

        let spin = SpinRules.Library(assets: sorted, removed: ["p4"], favorites: ["p5": true])
        let expected = Dictionary(grouping: assets.filter { !$0.isTrashed && $0.id != "p4" }) {
            LocalClock.dayKey($0.localDate)
        }
        #expect(spin.days.map(\.dayKey) == expected.keys.sorted())
        #expect(
            spin.days.allSatisfy { day in
                day.assets.map(\.id) == expected[day.dayKey]!.sorted(by: ByHeart.newestFirst).map(\.id)
            })
        #expect(spin.days.flatMap(\.assets).first { $0.id == "p5" }?.isFavorite == true)

        #expect(Spells.yearsAgoToday(sorted, today: today) == Spells.yearsAgoToday(assets, today: today))
        #expect(SpellTable.boxCovers(sorted) == SpellTable.boxCovers(assets))
    }

    @Test func theMinuteOfTheDayIsTheCalendars() {
        for asset in library() {
            let date = asset.localDate.addingTimeInterval(Double(asset.id.count) + 0.25)
            let parts = LocalClock.calendar.dateComponents([.hour, .minute], from: date)
            #expect(LocalClock.minuteOfDay(date) == parts.hour! * 60 + parts.minute!)
        }
    }
}

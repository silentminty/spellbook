import Foundation
import Testing
import UIKit
@testable import SpellBook

nonisolated private func favorite(
    _ id: String, day: Int = 20240101, hour: Int = 12, favorite: Bool = true, trashed: Bool = false, photo: Bool = true
) -> Asset {
    let date = LocalClock.dateFromDayKey(day).addingTimeInterval(Double(hour) * 3600)
    return Asset(
        id: id, fileCreatedAt: date, localOffsetHours: 0, isImage: photo, ratio: 1, isFavorite: favorite,
        isTrashed: trashed)
}

nonisolated private func ids(_ count: Int, prefix: String = "f") -> [Asset] {
    (0..<count).map { favorite("\(prefix)\($0)", day: 20240101 + $0) }
}

struct ByHeartRulesTests {
    @Test func theLibraryHoldsLiveFavoritesNewestFirstPhotosAndVideos() {
        let assets = [
            favorite("old", day: 20200101), favorite("video", day: 20240601, photo: false),
            favorite("new", day: 20240602),
            favorite("plain", favorite: false), favorite("trashed", trashed: true), favorite("removed"),
            favorite("tie-b", day: 20230101), favorite("tie-a", day: 20230101),
        ]
        let library = ByHeart.Library(assets: assets, removed: ["removed"])
        #expect(library.favorites.map(\.id) == ["new", "video", "tie-a", "tie-b", "old"])
        #expect(library.count == 5 && library.isAvailable)
    }

    @Test func aHeartGivenOrTakenAwayInTheAppCountsAtOnce() {
        let assets = [favorite("kept"), favorite("loses"), favorite("gains", favorite: false)]
        let library = ByHeart.Library(assets: assets, favorites: ["loses": false, "gains": true])
        #expect(Set(library.favorites.map(\.id)) == ["kept", "gains"])
    }

    @Test func wallClockDatesDecideTheOrder() {
        // Newer in UTC (Jan 2, 00:30) but Jan 1, 19:30 on the photographer's clock...
        let utcNewer = Asset(
            id: "utc-newer", fileCreatedAt: LocalClock.dateFromDayKey(20240102).addingTimeInterval(1800),
            localOffsetHours: -5, isImage: true, ratio: 1, isFavorite: true, isTrashed: false)
        // ...while this one is older in UTC (Jan 1, 23:00) but Jan 2, 01:00 on the wall clock.
        let wallNewer = Asset(
            id: "wall-newer", fileCreatedAt: LocalClock.dateFromDayKey(20240101).addingTimeInterval(23 * 3600),
            localOffsetHours: 2, isImage: true, ratio: 1, isFavorite: true, isTrashed: false)
        let library = ByHeart.Library(assets: [utcNewer, wallNewer])
        #expect(library.favorites.map(\.id) == ["wall-newer", "utc-newer"])
    }

    @Test func availabilityNeedsFiveFavorites() {
        #expect(!ByHeart.availability(count: 4).isAvailable)
        #expect(ByHeart.availability(count: 4).reason == "Needs 5 favorites")
        #expect(ByHeart.availability(count: 5).isAvailable)
        let four = ids(4) + [favorite("plain", favorite: false), favorite("trashed", trashed: true)]
        #expect(
            Spells.availability(.silver, assets: four, namedPeopleCount: 0, today: Date()).reason == "Needs 5 favorites"
        )
        #expect(Spells.availability(.silver, assets: ids(5), namedPeopleCount: 0, today: Date()).isAvailable)
        #expect(Spells.availability(.silver, assets: [], namedPeopleCount: 0, today: Date()).isAvailable == false)
    }

    @Test func theNameAndWordsChangedButTheSavedIdDidNot() {
        #expect(SpellID.silver.rawValue == "silver")
        #expect(SpellID.silver.title == "By heart")
        #expect(ByHeart.countLine(1) == "1 favorite" && ByHeart.countLine(312) == "312 favorites")
    }

    @Test func favoritesNeverShownComeFirstAndAreDrawnAtRandom() {
        let library = ByHeart.Library(assets: ids(8))
        var rng = SeededGenerator(seed: 7)
        let shown = ["f0", "f1", "f2", "f3"]
        var drawn: Set<String> = []
        for _ in 0..<60 {
            let pick = ByHeart.next(in: library, shown: shown, excluding: "f3", using: &rng)
            #expect(pick != nil && !shown.contains(pick!.id))
            drawn.insert(pick!.id)
        }
        #expect(drawn == ["f4", "f5", "f6", "f7"])
        var again = SeededGenerator(seed: 7), twice = SeededGenerator(seed: 7)
        #expect(
            ByHeart.next(in: library, shown: [], excluding: nil, using: &again)?.id
                == ByHeart.next(in: library, shown: [], excluding: nil, using: &twice)?.id)
    }

    @Test func afterThatTheOneShownLongestAgoComes() {
        let library = ByHeart.Library(assets: ids(5))
        var rng = SeededGenerator(seed: 1)
        let shown = ["f3", "f0", "f4", "f1", "f2"]
        #expect(ByHeart.next(in: library, shown: shown, excluding: "f2", using: &rng)?.id == "f3")
        // The current one is never brought again, even when it was shown longest ago.
        #expect(ByHeart.next(in: library, shown: shown, excluding: "f3", using: &rng)?.id == "f0")
    }

    @Test func aLoneFavoriteHasNoNextOne() {
        let library = ByHeart.Library(assets: ids(1))
        var rng = SeededGenerator(seed: 1)
        #expect(ByHeart.next(in: library, shown: ["f0"], excluding: "f0", using: &rng) == nil)
        #expect(ByHeart.next(in: ByHeart.Library(assets: []), shown: [], excluding: nil, using: &rng) == nil)
    }

    @Test func historyIgnoresWhatIsUnknownAndForgetsWhatIsGone() {
        let library = ByHeart.Library(assets: ids(3))
        var rng = SeededGenerator(seed: 3)
        // Ids of deleted favorites and repeats in an old saved history change nothing.
        let saved = ["gone", "f1", "f0", "f1", "other", "f2"]
        let kept = ByHeart.forgetting(saved, keeping: library)
        #expect(kept == ["f0", "f1", "f2"])
        #expect(ByHeart.next(in: library, shown: kept, excluding: "f2", using: &rng)?.id == "f0")
        // Even unpruned, ids that aren't favorites are never picked.
        #expect(
            ByHeart.next(in: library, shown: ["gone", "other", "f2", "f1"], excluding: "f1", using: &rng)?.id == "f0")
        #expect(ByHeart.recording("f0", in: ["f0", "f1", "f2"]) == ["f1", "f2", "f0"])
        #expect(ByHeart.recording("new", in: []) == ["new"])
    }

    @Test func swipingBackAndForwardReturnsAlongTheSameFavorites() {
        var trail = ByHeart.Trail(startingAt: "a")
        #expect(trail.back() == nil && trail.forward() == nil && trail.current == "a")
        trail.arrive("b")
        trail.arrive("c")
        #expect(trail.back() == "b" && trail.back() == "a" && trail.back() == nil)
        #expect(trail.forward() == "b" && trail.forward() == "c" && trail.forward() == nil)
        // A new favorite after going back drops what lay ahead.
        _ = trail.back()
        trail.arrive("d")
        #expect(trail.ids == ["a", "b", "d"] && trail.current == "d" && !trail.canGoForward)
    }

    @Test func theTrailCanBePeekedAtWithoutMoving() {
        var trail = ByHeart.Trail(startingAt: "a")
        #expect(trail.peekBack == nil && trail.peekForward == nil)
        trail.arrive("b")
        trail.arrive("c")
        #expect(trail.peekBack == "b" && trail.peekForward == nil && trail.current == "c")
        _ = trail.back()
        #expect(trail.peekBack == "a" && trail.peekForward == "c" && trail.current == "b")
        #expect(trail.back() == "a" && trail.forward() == "b")
    }

    @Test func aHeartTakenAwayLeavesTheTrail() {
        var trail = ByHeart.Trail(startingAt: "a")
        trail.arrive("b")
        trail.arrive("c")
        _ = trail.back()
        // The past one (a), the current one (b) and the next one (c) each lose their heart in turn.
        trail.forget(keeping: ByHeart.Library(assets: [favorite("a"), favorite("c")]))
        #expect(trail.ids == ["a", "c"] && trail.current == "a" && trail.canGoForward)
        trail.forget(keeping: ByHeart.Library(assets: [favorite("c")]))
        // With nothing left before its place, the page still finds the one ahead.
        #expect(trail.ids == ["c"] && trail.current == nil && !trail.canGoBack && trail.canGoForward)
        trail.forget(keeping: ByHeart.Library(assets: []))
        #expect(trail.ids.isEmpty && !trail.canGoBack && !trail.canGoForward)
    }

    @Test func twoVisitsLeftSideBySideBecomeOne() {
        var trail = ByHeart.Trail(startingAt: "a")
        trail.arrive("b")
        trail.arrive("a")
        trail.forget(keeping: ByHeart.Library(assets: [favorite("a")]))
        #expect(trail.ids == ["a"] && trail.current == "a" && !trail.canGoBack && !trail.canGoForward)
    }

    @Test func yearsRunNewestFirstAndTheCoverIsTheNewestFavorite() {
        let library = ByHeart.Library(assets: [
            favorite("a", day: 20210301), favorite("b", day: 20231224), favorite("c", day: 20210701),
            favorite("d", day: 20231231),
        ])
        let sections = ByHeart.sections(library.favorites)
        #expect(sections.map(\.year) == [2023, 2021])
        #expect(sections[0].assets.map(\.id) == ["d", "b"] && sections[0].cover?.id == "d")
        #expect(sections[1].assets.map(\.id) == ["c", "a"] && sections[1].subtitle == "2 favorites")
        #expect(ByHeart.sections([]).isEmpty)
    }

    @Test func aWallTakesTurnsWithUprightAndWideFavorites() {
        let assets = (0..<40).map { number -> Asset in
            var asset = favorite("f\(number)", day: 20240101 + number % 28)
            asset.ratio = number < 20 ? 0.75 : 1.333
            return asset
        }
        let library = ByHeart.Library(assets: assets)
        var rng = SeededGenerator(seed: 3)
        let first = ByHeart.others(in: library, count: 14, excluding: ["f0", "f30"], using: &rng)
        #expect(first.count == 14 && Set(first.map(\.id)).count == 14)
        #expect(!first.contains { $0.id == "f0" || $0.id == "f30" })
        #expect(first.prefix(6).map { $0.ratio < 1 } == [true, false, true, false, true, false])
        // The wall after it has other favorites, as long as there are enough.
        let used = Set(first.map(\.id))
        let second = ByHeart.others(in: library, count: 14, excluding: [], avoiding: used, using: &rng)
        #expect(second.count == 14 && used.isDisjoint(with: second.map(\.id)))
        let third = ByHeart.others(
            in: library, count: 14, excluding: [], avoiding: used.union(second.map(\.id)), using: &rng)
        #expect(third.count == 14 && Set(third.map(\.id)).count == 14)
    }

    @Test func aSmallLibraryGivesWhatItHasAndALargeOneIsOnlySampled() {
        var rng = SeededGenerator(seed: 9)
        let few = ByHeart.Library(assets: ids(5))
        #expect(ByHeart.others(in: few, count: 14, excluding: ["f0"], using: &rng).count == 4)
        #expect(ByHeart.others(in: ByHeart.Library(assets: []), count: 14, excluding: [], using: &rng).isEmpty)
        let many = ByHeart.Library(assets: ids(20_000))
        let start = Date()
        for _ in 0..<20 {
            #expect(ByHeart.others(in: many, count: 14, excluding: ["f0"], using: &rng).count == 14)
        }
        #expect(Date().timeIntervalSince(start) < 1)
    }

    @Test func aTradeTakesTheCurrentPlaceOnTheTrail() {
        var trail = ByHeart.Trail(startingAt: "a")
        trail.arrive("b")
        trail.arrive("c")
        _ = trail.back()
        trail.replaceCurrent(with: "x")
        #expect(trail.ids == ["a", "x", "c"] && trail.current == "x")
        // An earlier visit to the same favorite is forgotten, and the page stays where it is.
        trail.replaceCurrent(with: "a")
        #expect(trail.ids == ["a", "c"] && trail.current == "a" && !trail.canGoBack && trail.canGoForward)
    }

    @Test func allPhotosOpensOnTheNewestFavoriteOfTheYearInView() {
        let library = ByHeart.Library(assets: [
            favorite("a", day: 20210301), favorite("b", day: 20231224), favorite("c", day: 20210701),
        ])
        let sections = ByHeart.sections(library.favorites)
        #expect(ByHeart.timelineDay(year: 2021, in: sections) == LocalClock.dateFromDayKey(20210701))
        #expect(ByHeart.timelineDay(year: 2023, in: sections) == LocalClock.dateFromDayKey(20231224))
        #expect(ByHeart.timelineDay(year: 2022, in: sections) == nil)
    }

    @Test func theMiddleButtonNamesTheRealNumber() {
        #expect(ByHeart.allFavoritesLabel(312) == "All 312 favorites")
        #expect(ByHeart.allFavoritesLabel(1) == "All 1 favorite")
    }

    @Test func aHundredThousandFavoritesSortAndDrawQuickly() {
        let day = LocalClock.dateFromDayKey(20240101)
        let assets = (0..<100_000).map {
            Asset(
                id: "a\($0)", fileCreatedAt: day.addingTimeInterval(Double($0 * 600)), localOffsetHours: 0,
                isImage: true, ratio: 1, isFavorite: true, isTrashed: false)
        }
        let start = Date()
        let library = ByHeart.Library(assets: assets)
        var rng = SeededGenerator(seed: 5)
        let shown = (0..<50_000).map { "a\($0)" }
        #expect(ByHeart.next(in: library, shown: shown, excluding: nil, using: &rng) != nil)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func aHundredThousandFavoritesGroupByYearQuickly() {
        let day = LocalClock.dateFromDayKey(20100101)
        let assets = (0..<100_000).map {
            Asset(
                id: "a\($0)", fileCreatedAt: day.addingTimeInterval(Double($0 * 4000)), localOffsetHours: 0,
                isImage: true, ratio: 1, isFavorite: true, isTrashed: false)
        }
        let library = ByHeart.Library(assets: assets)
        let start = Date()
        let sections = ByHeart.sections(library.favorites)
        for section in sections {
            if let cover = section.cover { _ = PhotoMosaic(cover: cover, assets: section.assets) }
        }
        #expect(sections.reduce(0) { $0 + $1.assets.count } == 100_000)
        #expect(sections.count > 1 && sections.first?.year ?? 0 > sections.last?.year ?? 0)
        #expect(Date().timeIntervalSince(start) < 2)
    }
}

private enum FixtureError: Error { case failed }

@MainActor struct ByHeartStoreTests {
    private let server = URL(string: "https://heart.example")!
    private let otherServer = URL(string: "https://other-heart.example")!
    private let suite = "ByHeartStoreTests-\(UUID())"

    private func pipeline() -> ImagePipeline {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) {
            _ in
        }
        return ImagePipeline(cacheName: suite, thumbnailPath: { "/assets/\($0)/thumbnail" }) { _, _ in image }
    }

    private func settle(_ store: ByHeartStore, until ready: () -> Bool) async {
        for _ in 0..<200 where !ready() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func everyFavoriteArrivesOnceBeforeAnyComesBack() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 11)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        #expect(store.spellAvailability == nil)
        await store.updateLibrary(ids(6)).value
        #expect(store.count == 6 && store.spellAvailability?.isAvailable == true && store.current == nil)
        var seen: [String] = []
        for _ in 0..<6 {
            await settle(store) { store.next != nil }
            seen.append(try #require(store.arrive()).photo.id)
        }
        #expect(Set(seen).count == 6)
        #expect(store.current?.photo.id == seen.last)
        // The seventh is the one shown longest ago.
        await settle(store) { store.next != nil }
        #expect(store.arrive()?.photo.id == seen.first)
    }

    @Test func theNextFavoriteIsReadyWithItsPhotoWhileTheCurrentOneIsOnScreen() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 2)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(6)).value
        await settle(store) { store.next?.image != nil }
        let prepared = try #require(store.next)
        #expect(prepared.image != nil)
        #expect(store.arrive()?.photo.id == prepared.photo.id)
        #expect(store.current?.image != nil)
    }

    @Test func aLibraryChangeNeitherBlocksASwipeNorReplacesTheNextFavorite() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 6)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(40)).value
        await settle(store) { store.next?.image != nil }
        let waiting = try #require(store.next).photo.id
        await store.updateLibrary(ids(41)).value
        #expect(store.next?.photo.id == waiting && store.next?.image != nil)
        // The library is being sorted again: the swipe still brings the one that was waiting.
        let sorting = store.updateLibrary(ids(42))
        #expect(store.arrive()?.photo.id == waiting)
        #expect(store.next != nil && store.next?.photo.id != waiting)
        await sorting.value
        #expect(store.current?.photo.id == waiting && store.count == 42)
    }

    @Test func availabilityIsObservedFromBeforeTheFirstSort() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 6)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await confirmation { changed in
            withObservationTracking {
                _ = store.spellAvailability
            } onChange: {
                changed()
            }
            await store.updateLibrary(ids(5)).value
        }
    }

    @Test func goingBackAndForwardKeepsThePathAndDoesNotChangeWhatWasShown() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 4)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(8)).value
        await settle(store) { store.next != nil }
        let first = try #require(store.arrive()).photo.id
        store.beginTrail()
        #expect(!store.canGoBack)
        await settle(store) { store.next != nil }
        let second = try #require(store.goForward()).photo.id
        await settle(store) { store.next != nil }
        let third = try #require(store.goForward()).photo.id
        let saved = defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String]
        #expect(saved == [first, second, third])
        #expect(store.goBack()?.photo.id == second && store.goBack()?.photo.id == first && store.goBack() == nil)
        #expect(store.goForward()?.photo.id == second && store.goForward()?.photo.id == third)
        #expect(defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String] == saved)
        // Past the end of the path a new favorite arrives.
        await settle(store) { store.next != nil }
        let fourth = try #require(store.goForward()).photo.id
        #expect(![first, second, third].contains(fourth))
        store.endTrail()
    }

    @Test func aWallStaysAsItWasAndTwoPhotosCanTradePlacesOnIt() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 6)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        let assets = ids(60)
        await store.updateLibrary(assets).value
        let first = try #require(store.arrive()).photo.id
        store.beginTrail()
        let wall = store.wall(around: first)
        #expect(wall.others.count == ByHeartWall.mostOthers && !wall.others.contains { $0.id == first })
        #expect(store.wall(around: first) == wall)
        let next = try #require(store.next).photo.id
        #expect(store.wall(around: next).id != wall.id)
        #expect(Set(store.wall(around: next).others.map(\.id)).isDisjoint(with: wall.others.map(\.id) + [first]))

        // The same wall, with the two in each other's places; the small one now counts as shown.
        let small = wall.others[3].id
        #expect(store.enlarge(small)?.photo.id == small && store.current?.photo.id == small)
        let traded = store.wall(around: small)
        #expect(traded.id == wall.id && traded.others[3].id == first)
        #expect(traded.others.indices.allSatisfy { $0 == 3 || traded.others[$0] == wall.others[$0] })
        let saved = defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String]
        #expect(saved == [first, small])
        #expect(store.enlarge("nowhere") == nil && store.enlarge(small) == nil && !store.canGoBack)

        // Swiping on and back finds the wall as it was left.
        _ = try #require(store.goForward())
        #expect(store.goBack()?.photo.id == small && store.wall(around: small) == traded)

        // A favorite that is gone leaves the wall, and another takes its place.
        let gone = traded.others[0].id
        await store.updateLibrary(assets, removed: [gone]).value
        let mended = store.wall(around: small)
        #expect(mended.id == wall.id && mended.others.count == ByHeartWall.mostOthers)
        #expect(!mended.others.contains { $0.id == gone } && Set(mended.others.map(\.id)).count == mended.others.count)
        store.endTrail()
        #expect(store.wall(around: small) == mended)
    }

    @Test func fiveFavoritesFillAWallWithTheOtherFour() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 2)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(5)).value
        let first = try #require(store.arrive()).photo.id
        #expect(Set(store.wall(around: first).others.map(\.id)) == Set(ids(5).map(\.id)).subtracting([first]))
    }

    @Test func thePageOpensAtAFavoriteOutOfTurnAndSwipingGoesOnFromThere() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 3)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        func shown() -> [String]? {
            defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String]
        }
        #expect(store.arrive(at: "f3") == nil)
        await store.updateLibrary(ids(6)).value
        let first = try #require(store.arrive()).photo.id
        let wanted = first == "f3" ? "f4" : "f3"
        #expect(store.arrive(at: wanted)?.photo.id == wanted)
        store.beginTrail()
        #expect(store.current?.photo.id == wanted && !store.canGoBack && shown() == [first, wanted])
        // The one already on show can be opened too.
        #expect(store.arrive(at: wanted)?.photo.id == wanted && shown() == [first, wanted])
        // Not a favorite: nothing changes.
        #expect(store.arrive(at: "gone") == nil && store.current?.photo.id == wanted)
        let next = try #require(store.goForward()).photo.id
        #expect(next != first && next != wanted)
        #expect(store.goBack()?.photo.id == wanted && store.goBack() == nil)
        store.endTrail()
    }

    @Test func aHeartTakenAwayFromTheCurrentFavoriteClearsItAndTheNextOneIsPickedAgain() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 9)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        let assets = ids(7)
        await store.updateLibrary(assets).value
        await settle(store) { store.next != nil }
        let shown = try #require(store.arrive()).photo.id
        await settle(store) { store.next != nil }
        let upcoming = try #require(store.next).photo.id
        await store.updateLibrary(assets, favorites: [shown: false, upcoming: false]).value
        #expect(store.current == nil && store.count == 5 && store.spellAvailability?.isAvailable == true)
        await settle(store) { store.next != nil }
        let replacement = try #require(store.next).photo.id
        #expect(replacement != shown && replacement != upcoming)
        #expect(store.arrive()?.photo.id == replacement)
        // The favorite that lost its heart is forgotten, not remembered as shown.
        let saved = defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String]
        #expect(saved == [replacement])
    }

    @Test func fewerThanFiveFavoritesKeepWorkingAndNoneSaysNothingToShow() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 1)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(3)).value
        #expect(store.spellAvailability?.isAvailable == false)
        await settle(store) { store.next != nil }
        #expect(store.arrive() != nil)
        await store.updateLibrary([]).value
        #expect(store.count == 0 && store.current == nil && store.next == nil && store.favorites.isEmpty)
        #expect(store.arrive() == nil)
    }

    @Test func whatWasShownIsSavedPerServerAndAnUnknownHistoryIsIgnored() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(["gone", 42, "f0"] as [Any], forKey: "spells.byHeart.shown.\(otherServer.absoluteString)")
        defaults.set(["f0", "f1", "f2", "f3", "f4", "f5"], forKey: "spells.byHeart.shown.\(server.absoluteString)")
        let pipeline = pipeline()
        let store = ByHeartStore(server: server, pipeline: pipeline, defaults: defaults, seed: 8)
        let other = ByHeartStore(server: otherServer, pipeline: pipeline, defaults: defaults, seed: 8)
        defer {
            store.stop()
            other.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(6)).value
        await other.updateLibrary(ids(6)).value
        await settle(store) { store.next != nil }
        // Everything was shown on this server: the one shown longest ago comes first.
        #expect(store.arrive()?.photo.id == "f0")
        // The other server's saved list isn't a list of ids, so nothing counts as shown there.
        await settle(other) { other.next != nil }
        #expect(other.arrive() != nil)
        let saved = defaults.array(forKey: "spells.byHeart.shown.\(otherServer.absoluteString)") as? [String]
        #expect(saved?.count == 1)
    }

    @Test func thePeeksShowWhatTheSwipesBringAndTheOneThatSlidInBecomesCurrent() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 12)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(9)).value
        await settle(store) { store.next != nil }
        _ = try #require(store.arrive())
        store.beginTrail()
        #expect(store.peekBack() == nil)
        // New favorite ahead: the peek is the prepared next one, and it is the one that arrives.
        await settle(store) { store.next != nil }
        let ahead = try #require(store.peekForward()).photo.id
        #expect(ahead == store.next?.photo.id)
        let second = try #require(store.goForward(expecting: ahead)).photo.id
        #expect(second == ahead && store.current?.photo.id == ahead)
        // Going back, the peek of the forward side is the favorite just left, and of the back side the first.
        let first = try #require(store.peekBack()).photo.id
        let back = try #require(store.goBack()).photo.id
        #expect(back == first && store.peekBack() == nil && store.peekForward()?.photo.id == second)
        #expect(store.goForward(expecting: second)?.photo.id == second)
        // A peek changes nothing: no history, no position.
        let saved = defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String]
        _ = store.peekForward(); _ = store.peekBack()
        #expect(defaults.array(forKey: "spells.byHeart.shown.\(server.absoluteString)") as? [String] == saved)
        #expect(store.current?.photo.id == second)
    }

    @Test func aFavoriteThatSlidInIsTheOneThatArrivesEvenIfTheNextOneWasPickedAgain() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = ByHeartStore(server: server, pipeline: pipeline(), defaults: defaults, seed: 21)
        defer {
            store.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        await store.updateLibrary(ids(10)).value
        await settle(store) { store.next != nil }
        _ = try #require(store.arrive())
        store.beginTrail()
        await settle(store) { store.next != nil }
        let slid = try #require(store.peekForward()).photo.id
        // The library changes so that the waiting favorite lost its heart: another one is picked meanwhile.
        await store.updateLibrary(ids(10), favorites: [slid: false]).value
        await settle(store) { store.next != nil }
        let other = try #require(store.next).photo.id
        #expect(other != slid)
        // The slid-in photo is no longer a favorite, so the page gets the one that is ready instead.
        #expect(store.goForward(expecting: slid)?.photo.id == other)
        // A favorite that is still one arrives as expected, and the prepared one keeps waiting.
        let waiting = try #require(store.next).photo.id
        let expected = try #require(store.favorites.first { $0.id != waiting && $0.id != other }).id
        #expect(store.goForward(expecting: expected)?.photo.id == expected)
        #expect(store.next?.photo.id == waiting)
        store.endTrail()
    }

    @Test func theTileOwesItsFirstArrivalUntilItIsTaken() {
        let store = ByHeartStore(
            server: server, pipeline: pipeline(), defaults: UserDefaults(suiteName: suite) ?? .standard)
        defer { store.stop() }
        #expect(store.tileOpening == .firstFavorite)
        store.tileOpening = nil
        #expect(store.tileOpening == nil)
    }
}

import Foundation
import Testing
@testable import immich_native

struct SpellCasterTests {
    @Test @MainActor func savedDayReturnsThroughTheShelfToToday() {
        let router = Router()
        SpellCaster.openDaydream(minute: 965, router: router)
        router.push(.savedDays)
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home).title == "Daydream")
        let id = UUID()
        router.push(.savedDay(id))
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home).title == "Saved days")
        router.push(.allPhotos)
        #expect(BackTarget.below(path: router.paths[.home] ?? [], root: .home).title == "Daydream")
        router.pop(in: .home)
        router.pop(in: .home)
        #expect(router.paths[.home] == [.daydream, .savedDays])
        router.pop(in: .home)
        #expect(router.paths[.home] == [.daydream])
        #expect(router.daydreamTileMinute == 965)
    }

    @Test func onlyTheActionlessStandInsDontCast() {
        let silent: Set<SpellID> = [.goldenHour, .whereItBegan]
        for spell in SpellID.allCases {
            #expect(SpellCaster.casts(spell) == !silent.contains(spell), "\(spell)")
        }
    }

    @Test @MainActor func daydreamOpensOnceAndNamesTheReturnFromAllPhotos() {
        let router = Router()
        SpellCaster.openDaydream(minute: 965, router: router)
        SpellCaster.openDaydream(router: router)
        #expect(router.daydreamTileMinute == 965)
        #expect(router.paths[.home] == [.daydream])
        #expect(SpellID.impossibleDay.rawValue == "impossible-day")
        router.openAllPhotos(on: Date())
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.impossibleDay), title: "Daydream"))
    }

    @Test @MainActor func livePortraitsOpensOnHomeWithOrWithoutAPortrait() {
        let router = Router()
        SpellCaster.openLivePortraits(router: router)
        SpellCaster.openLivePortraits(assetID: "today", router: router)

        #expect(router.paths[.home] == [.livePortraits(assetId: nil), .livePortraits(assetId: "today")])
        #expect(router.viewer == nil)
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.livePortraits), title: "Live portraits"))
    }

    @Test func everyRealSpellCasts() {
        for spell: SpellID in [
            .yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play, .silver, .passport,
            .impossibleDay, .wideWorld,
        ] {
            #expect(SpellCaster.casts(spell))
        }
    }

    @Test @MainActor func wideWorldOpensOnHomeOnceAndTheBackOrbNamesIt() {
        let router = Router()
        SpellCaster.cast(.wideWorld, data: SpellDeckData(), router: router)
        SpellCaster.openWideWorld(assetID: "another", router: router)
        #expect(router.paths[.home] == [.wideWorldPlaces(current: nil)])
        router.openAllPhotos(on: Date())
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == Route.wideWorldPlaces(current: nil).backTarget)
    }

    @Test @MainActor func byHeartOpensOnHomeOnceAndItsBackOrbNamesIt() {
        let router = Router()
        SpellCaster.openByHeart(router: router)
        SpellCaster.openByHeart(router: router)
        #expect(router.paths[.home] == [.byHeart(opening: .arrival)])
        router.openAllPhotos(on: Date())
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: "heart.fill", title: "By heart"))
        #expect(Route.byHeart() == Route.byHeart(opening: .arrival))
        #expect(Route.byHeart(opening: .standingStill) != Route.byHeart())
    }

    @Test @MainActor func atlasOpensOnHomeAndAllPhotosReturnsToAtlas() {
        let router = Router()
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        #expect(router.section == .home)
        #expect(router.paths[.home] == [.atlas])
        let day = LocalClock.date(year: 2024, month: 3, day: 18)
        router.openAllPhotos(on: day)
        #expect(router.paths[.home] == [.atlas, .allPhotos])
        #expect(router.allPhotosDay == day)
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.passport), title: "Atlas"))
    }

    @Test @MainActor func atlasCarriesTheTilePlaceUntilItsHomeRouteIsPopped() {
        let router = Router()
        let point = GeoPoint(lat: -33, lon: 151)
        SpellCaster.openAtlas(at: point, router: router)
        SpellCaster.openAtlas(router: router)
        #expect(router.paths[.home] == [.atlas])
        #expect(router.showsAtlas && router.atlasTilePlace == point)
        router.openAllPhotos(on: Date())
        #expect(router.atlasTilePlace == point)
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.passport), title: "Atlas"))
        router.pop(in: .home)
        router.pop(in: .home)
        #expect(!router.showsAtlas && router.atlasTilePlace == nil)
        SpellCaster.cast(.passport, data: SpellDeckData(), router: router)
        #expect(router.showsAtlas && router.atlasTilePlace == nil)
    }

    @Test @MainActor func atlasPhotosAndTheirViewerKeepAtlasOnTheHomeStack() {
        let router = Router()
        let point = GeoPoint(lat: -33, lon: 151)
        _ = router.openAtlas(at: point)
        let area = Atlas.Library.OpenArea(assetIDs: ["photo"], anchorID: "photo", level: 0)
        let photos = AtlasPhotoRoute(id: UUID(), area: area, title: "Sydney", revision: 1, omittingCountry: false)
        router.push(.atlasPhotos(photos))
        #expect(BackTarget.below(path: router.paths[.home, default: []], root: .home).title == "Atlas")
        let day = LocalClock.date(year: 2025, month: 1, day: 1)
        router.openAllPhotos(on: day)
        #expect(BackTarget.below(path: router.paths[.home, default: []], root: .home).title == "Sydney")

        let asset = Asset(
            id: "photo", fileCreatedAt: day, localOffsetHours: 0, isImage: true, ratio: 1,
            isFavorite: false, isTrashed: false)
        router.openViewer([asset], at: 0)
        #expect(router.viewer != nil && router.showsAtlas && router.atlasTilePlace == point)
        router.closeAtlasPhotos(photos, in: .home)
        #expect(router.paths[.home] == [.atlas] && router.viewer == nil)
        #expect(router.showsAtlas && router.atlasTilePlace == point)
        router.pop(in: .home)
        #expect(!router.showsAtlas && router.atlasTilePlace == nil)
    }

    @Test @MainActor func atlasSectionAndHomePageShareTheFilterUntilBothClose() async {
        let router = Router()
        let store = AtlasStore(server: URL(string: "https://atlas.example")!)
        let pick = PersonTimeline.Together(ids: ["person"])
        let tile = GeoPoint(lat: -33, lon: 151)
        router.go(.atlas)
        #expect(router.showsAtlas && router.atlasIsOnTop(in: .atlas, isSectionRoot: true, inSearchStack: false))

        await store.setFilter(pick, anchoredAt: "person", entries: [])?.value
        #expect(store.appliedFilter == pick)

        _ = router.openAtlas(at: tile)
        router.pop(in: .home)
        store.navigationChanged(isOpen: router.showsAtlas)
        #expect(store.appliedFilter == pick && router.atlasTilePlace == nil)

        _ = router.openAtlas(at: tile)
        router.go(.allPhotos)
        store.navigationChanged(isOpen: router.showsAtlas)
        #expect(store.appliedFilter == pick)
        router.pop(in: .home)
        store.navigationChanged(isOpen: router.showsAtlas)
        #expect(!router.showsAtlas && store.appliedFilter.isEmpty && store.peoplePick.isEmpty)
    }

    @Test @MainActor func atlasSectionPhotosAndTimelineReturnToTheMap() {
        let router = Router()
        router.go(.atlas)
        let area = Atlas.Library.OpenArea(assetIDs: ["photo"], anchorID: "photo", level: 0)
        let photos = AtlasPhotoRoute(id: UUID(), area: area, title: "Sydney", revision: 1, omittingCountry: false)
        router.push(.atlasPhotos(photos))
        #expect(!router.atlasIsOnTop(in: .atlas, isSectionRoot: true, inSearchStack: false))
        #expect(
            router.showsAtlas
                && BackTarget.below(path: router.paths[.atlas, default: []], root: .atlas) == Route.atlas.backTarget)

        let day = LocalClock.date(year: 2025, month: 1, day: 1)
        router.openAllPhotos(on: day)
        #expect(router.paths[.atlas] == [.atlasPhotos(photos), .allPhotos] && router.allPhotosDay == day)
        router.closeAtlasPhotos(photos, in: .atlas)
        #expect(router.atlasIsOnTop(in: .atlas, isSectionRoot: true, inSearchStack: false))
        router.openAllPhotos(on: day)
        router.pop(in: .atlas)
        #expect(router.atlasIsOnTop(in: .atlas, isSectionRoot: true, inSearchStack: false))
    }

    @Test @MainActor func spinOpensOnHomeAndTimelineReturnsToTheProjector() {
        let router = Router()
        SpellCaster.openSpin(router: router)
        #expect(router.paths[.home] == [.spin()])
        #expect(router.viewer == nil)

        let day = LocalClock.date(year: 2019, month: 10, day: 5)
        router.openAllPhotos(on: day)
        #expect(router.allPhotosDay == day)
        #expect(router.paths[.home] == [.spin(), .allPhotos])
        #expect(
            BackTarget.below(path: router.paths[.home] ?? [], root: .home)
                == BackTarget(icon: SpellLore.emblem(.spin), title: "Spin"))

        router.pop(in: .home)
        router.pop(in: .home)
        SpellCaster.openSpin(startSpinning: true, router: router)
        #expect(router.paths[.home] == [.spin(startSpinning: true)])
    }

    @Test @MainActor func castingSpinStartsThePageAndDuplicateCastsOpenOnlyOnce() {
        let router = Router()
        SpellCaster.cast(.spin, data: SpellDeckData(), router: router)
        SpellCaster.cast(.spin, data: SpellDeckData(), router: router)
        #expect(router.paths[.home] == [.spin(startSpinning: true)])
    }
}

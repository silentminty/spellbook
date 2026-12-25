import Foundation
import Testing
@testable import immich_native

@MainActor
struct AllPhotosAssetLandingTests {
    @Test func landsInTheCurrentStackAfterTheViewerCloses() {
        let router = Router()
        router.section = .people
        let year = Route.personYear(personId: "person", year: 2024, month: 7)
        router.push(year)
        router.paths[.home] = [.palette(year: 2024)]
        let photo = asset("photo")

        router.revealInAllPhotosAfterViewer(photo)

        #expect(router.paths[.people] == [year])
        #expect(router.allPhotosAsset == nil)
        router.viewerDidDismiss()

        #expect(router.section == .people)
        #expect(router.paths[.people] == [year, .allPhotos])
        #expect(router.paths[.home] == [.palette(year: 2024)])
        #expect(router.allPhotosAsset == AllPhotosAssetTarget(photo))

        router.allPhotosAsset = nil
        router.viewerDidDismiss()
        #expect(router.allPhotosAsset == nil)
    }

    @Test func reusesAllPhotosAtTheSectionRootAndAsAPushedPage() {
        let router = Router()
        router.section = .allPhotos
        router.openAllPhotos(at: asset("from-root"))
        #expect(router.paths[.allPhotos, default: []].isEmpty)
        #expect(router.allPhotosAsset?.id == "from-root")

        router.section = .home
        router.paths[.home] = [.palette(year: 2024), .allPhotos]
        router.openAllPhotos(at: asset("from-pushed-grid"))
        #expect(router.paths[.home] == [.palette(year: 2024), .allPhotos])
        #expect(router.allPhotosAsset?.id == "from-pushed-grid")
    }

    @Test func pushesOverTheCurrentPageEvenWhenAllPhotosIsBelowIt() {
        let router = Router()
        router.section = .allPhotos
        router.push(.settings)

        router.openAllPhotos(at: asset("photo"))

        #expect(router.paths[.allPhotos] == [.settings, .allPhotos])
    }

    @Test func presentsTheViewerAndAllPhotosInTheModalSearchStack() {
        let router = Router()
        router.paths[.home] = [.allPhotos]
        router.paths[.search] = [.settings]
        router.openSearch()
        let first = asset("search-result")
        router.openViewer([first], at: 0)
        #expect(router.searchViewer?.photos.count == 1)
        #expect(router.searchViewer?.photos[safe: 0] == first)
        #expect(router.viewer == nil)

        router.revealInAllPhotosAfterViewer(first)
        router.searchViewer = nil
        router.viewerDidDismiss(inSearchStack: true)
        #expect(router.showSearch)
        #expect(router.searchPath == [.allPhotos])
        #expect(router.paths[.home] == [.allPhotos])
        #expect(router.paths[.search] == [.settings])

        router.openAllPhotos(at: asset("from-search-grid"), inSearchStack: true)
        #expect(router.searchPath == [.allPhotos])
        #expect(router.allPhotosAsset?.id == "from-search-grid")
    }

    @Test func leavingTheDestinationDiscardsThePendingAssetJump() {
        let router = Router()
        router.push(.palette(year: 2024))
        router.openAllPhotos(at: asset("photo"))

        router.pop(in: .home)
        #expect(router.allPhotosAsset == nil)

        router.openSearch()
        router.openAllPhotos(at: asset("search-result"), inSearchStack: true)
        router.searchPath.removeAll()
        #expect(router.allPhotosAsset == nil)
    }

    @Test func assetDayAndMonthRequestsReplaceOneAnother() {
        let router = Router()
        let date = LocalClock.date(year: 2024, month: 7, day: 10)
        router.allPhotosMonth = date
        router.openAllPhotos(at: asset("photo"))
        #expect(router.allPhotosMonth == nil)

        router.allPhotosDay = date
        #expect(router.allPhotosAsset == nil)
        router.openAllPhotos(at: asset("photo"))
        #expect(router.allPhotosDay == nil)

        router.allPhotosMonth = date
        #expect(router.allPhotosAsset == nil)
    }

    @Test func matchesTheExactIDAndUsesTheCaptureDayAcrossAMonthBoundary() {
        let utc = LocalClock.date(year: 2024, month: 7, day: 31).addingTimeInterval(23 * 3600)
        let photo = asset("target", utc: utc, offset: 2)
        let neighbor = asset("other", utc: utc, offset: 2)
        let target = AllPhotosAssetTarget(photo)

        #expect(target.day == LocalClock.date(year: 2024, month: 8, day: 1))
        #expect(target.monthKeys == [202408, 202407])
        #expect(target.item(in: [neighbor, photo]) == 1)
        #expect(target.item(in: [neighbor]) == nil)
        #expect(AllPhotosAssetTarget(neighbor).item(in: [neighbor, photo]) == 0)
    }

    private func asset(_ id: String, utc: Date = LocalClock.date(year: 2024, month: 7), offset: Double = 0) -> Asset {
        Asset(
            id: id, fileCreatedAt: utc, localOffsetHours: offset, isImage: true, ratio: 1,
            isFavorite: false, isTrashed: false)
    }
}

import Foundation
import Testing
@testable import immich_native

struct PersonYearPageTests {
    @Test func monthSectionsAndViewerFollowTheDisplayedOrder() throws {
        let timeline = PersonTimeline(assets: [
            entry("earlier-year", year: 2023),
            entry("february", month: 2),
            entry("first-july", month: 7, day: 1, video: true),
            entry("july-pick", month: 7, day: 2),
            entry("last-july", month: 7, day: 3),
            entry("trashed", month: 8, trashed: true),
            entry("early-video", month: 9, day: 1, video: true),
            entry("latest-video", month: 9, day: 2, video: true),
        ])
        let page = PersonYearPage(year: 2024, timeline: timeline)
        // Newest first, like All photos: December → January, and newest first inside each month after its cover.
        #expect(page.months.map(\.id) == [202409, 202407, 202402])
        #expect(page.months.map(\.photos.cover.id) == ["latest-video", "july-pick", "february"])
        #expect(
            page.assets.map(\.id) == [
                "latest-video", "early-video", "july-pick", "last-july", "first-july", "february",
            ])

        let july = try #require(page.months.first { $0.id == 202407 })
        #expect(july.date == LocalClock.date(year: 2024, month: 7))
    }

    @Test func initialScrollTargetsAnyPopulatedMonth() {
        let timeline = PersonTimeline(assets: [entry("first", month: 2), entry("last", month: 9)])
        let page = PersonYearPage(year: 2024, timeline: timeline)
        #expect(page.initialSection(month: 2) == 202402)
        #expect(page.initialSection(month: 9) == 202409)
        #expect(page.initialSection(month: 7) == nil)
        #expect(page.initialSection(month: nil) == nil)

        let empty = PersonYearPage(year: 2023, timeline: timeline)
        #expect(empty.initialSection(month: 2) == nil)
        #expect(empty.assets.isEmpty)
    }

    @Test(arguments: [3, 6])
    func mosaicFillsBothRowsNextToTheCoverBeforeAddingAnotherRow(columns: Int) {
        let cover = entry("cover").asset
        let sideCapacity = columns == 3 ? 2 : 8
        for count in [0, 1, sideCapacity, sideCapacity + columns + 1] {
            let tiles = (0..<count).map { entry(String($0)).asset }
            let mosaic = PhotoMosaic(cover: cover, assets: [cover] + tiles)
            let split = mosaic.split(columns: columns)
            #expect(split.beside.count == min(sideCapacity, count))
            #expect(split.beside.map(\.id) + split.below.map(\.id) == tiles.map(\.id))
            #expect(mosaic.pageOrder.map(\.id) == ["cover"] + tiles.map(\.id))
        }
    }

    @Test func personYearAndItsTimelineReturnToPeople() {
        let router = Router()
        let people = Route.people("person")
        let year = Route.personYear(personId: "person", year: 2024, month: 7)
        let peopleTarget = BackTarget(icon: "person.2", title: "People")
        router.push(people)
        router.push(year)
        let path = router.paths[.home] ?? []
        #expect(BackTarget.below(path: path, root: .home) == peopleTarget)
        #expect(BackTarget.below(path: [year], root: .people) == peopleTarget)

        let july = LocalClock.date(year: 2024, month: 7)
        router.openAllPhotos(inMonth: july)
        let timelinePath = router.paths[.home] ?? []
        #expect(timelinePath == [people, year, .allPhotos])
        #expect(router.allPhotosMonth == july)
        #expect(BackTarget.below(path: timelinePath, root: .home) == peopleTarget)
        router.pop(in: .home)
        #expect(router.paths[.home] == [people, year])
    }

    private func entry(
        _ id: String, year: Int = 2024, month: Int = 1, day: Int = 1,
        video: Bool = false, trashed: Bool = false
    ) -> PersonAsset {
        PersonAsset(
            asset: Asset(
                id: id, fileCreatedAt: LocalClock.date(year: year, month: month, day: day),
                localOffsetHours: 0, isImage: !video, ratio: 1,
                isFavorite: false, isTrashed: trashed))
    }
}

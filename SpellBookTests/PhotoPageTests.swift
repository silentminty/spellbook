import SwiftUI
import Testing
@testable import SpellBook

struct PhotoHeadingTests {
    private let now = LocalClock.date(year: 2026, month: 12, day: 25).addingTimeInterval(20 * 3600)

    private func heading(_ year: Int, _ month: Int, _ day: Int, place: String? = "Vík, Iceland") -> PhotoHeading {
        PhotoHeading(
            date: LocalClock.date(year: year, month: month, day: day).addingTimeInterval(18 * 3600 + 42 * 60),
            now: now, place: place)
    }

    private func weekday(_ year: Int, _ month: Int, _ day: Int) -> String {
        LocalClock.string(LocalClock.date(year: year, month: month, day: day), .weekdayShort)
    }

    @Test func todayAndYesterdayAreCalledThat() {
        #expect(heading(2026, 12, 25).title == "Today")
        #expect(heading(2026, 12, 25).detail == "\(weekday(2026, 12, 25)) · 18:42 · Vík, Iceland")
        #expect(heading(2026, 12, 24).title == "Yesterday")
    }

    @Test func aDayThisYearHasNoYear() {
        let heading = heading(2026, 12, 19)
        #expect(heading.title == LocalClock.string(LocalClock.date(year: 2026, month: 12, day: 19), .dayMonthLong))
        #expect(heading.detail == "\(weekday(2026, 12, 19)) · 18:42 · Vík, Iceland")
    }

    @Test func anotherYearJoinsTheSmallLine() {
        let heading = heading(2024, 4, 11)
        #expect(heading.title == LocalClock.string(LocalClock.date(year: 2024, month: 4, day: 11), .dayMonthLong))
        #expect(heading.detail == "\(weekday(2024, 4, 11)) · 2024 · 18:42 · Vík, Iceland")
    }

    @Test func withoutAPlaceTheLineEndsWithTheTime() {
        #expect(heading(2026, 12, 19, place: nil).detail == "\(weekday(2026, 12, 19)) · 18:42")
        #expect(heading(2026, 12, 19, place: "").detail == "\(weekday(2026, 12, 19)) · 18:42")
        #expect(heading(2026, 12, 19, place: nil).shortDetail == heading(2026, 12, 19, place: nil).detail)
    }

    @Test func aLongPlaceShortensToItsTown() {
        #expect(heading(2026, 12, 19).shortDetail == "\(weekday(2026, 12, 19)) · 18:42 · Vík")
    }
}

@MainActor struct PhotoPageOriginTests {
    private let photo = Asset(
        id: "a", fileCreatedAt: LocalClock.date(year: 2026, month: 12, day: 20), localOffsetHours: 0,
        isImage: true, ratio: 1, isFavorite: false, isTrashed: false)

    @Test func backShowsThePageTheViewerCovers() {
        let router = Router()
        router.openViewer([photo], at: 0)
        #expect(router.viewer?.underneath == BackTarget(icon: "house", title: "Home"))
        #expect(router.viewer?.isOverAllPhotos == false)

        router.push(.byHeart())
        router.openViewer([photo], at: 0)
        #expect(router.viewer?.underneath == BackTarget(icon: SpellLore.emblem(.silver), title: "By heart"))
        #expect(router.viewer?.isOverAllPhotos == false)
    }

    @Test func openedFromAllPhotosBackAlreadyLeadsThere() {
        let router = Router()
        router.section = .allPhotos
        router.openViewer([photo], at: 0)
        #expect(router.viewer?.isOverAllPhotos == true)

        router.push(.settings)
        router.openViewer([photo], at: 0)
        #expect(router.viewer?.isOverAllPhotos == false)

        router.section = .home
        router.push(.palette(year: 2026))
        router.push(.allPhotos)
        router.openViewer([photo], at: 0)
        #expect(router.viewer?.isOverAllPhotos == true)
    }

    @Test func overSearchItShowsSearch() {
        let router = Router()
        router.section = .allPhotos
        router.openSearch()
        router.openViewer([photo], at: 0)
        #expect(router.searchViewer?.underneath == BackTarget(icon: "magnifyingglass", title: "Search"))
        #expect(router.searchViewer?.isOverAllPhotos == false)

        router.searchPath = [.allPhotos]
        router.openViewer([photo], at: 0)
        #expect(router.searchViewer?.isOverAllPhotos == true)
    }
}

@MainActor struct ViewerRoomTests {
    @Test func thePhotoGetsTheRoomBetweenTheControls() {
        let room = ViewerRoom(
            size: CGSize(width: 402, height: 874), insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
            headerHeight: 70)
        let photo = room.photoRegion(video: false)
        #expect(photo.minX == 12 && photo.maxX == 390)
        // Safe area 62, 8 above the lines, the lines 70, gap 18.
        #expect(photo.minY == 158)
        // Safe area 34, 6 below the bar, the bar 56, gap 18.
        #expect(photo.maxY == 760)
        #expect(room.photoRegion(video: true).maxY == photo.maxY - ViewerRoom.videoControls)
    }

    @Test func onlyAWideAndTallCardHasTheMapBesideTheWords() {
        // iPad: a wide photo in both orientations, an upright one, a panorama grown to the least height.
        #expect(ViewerRoom.isWideCard(CGSize(width: 809, height: 607)))
        #expect(ViewerRoom.isWideCard(CGSize(width: 788, height: 591)))
        #expect(!ViewerRoom.isWideCard(CGSize(width: 455, height: 607)))
        #expect(ViewerRoom.isWideCard(CGSize(width: 1148, height: 420)))
        // iPhone, upright and on its side.
        #expect(!ViewerRoom.isWideCard(CGSize(width: 378, height: 420)))
        #expect(!ViewerRoom.isWideCard(CGSize(width: 820, height: 240)))
    }
}

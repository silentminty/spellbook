import Testing
@testable import immich_native

@MainActor
struct AllPhotosOnScreenTests {
    @Test func timelinePushedOnHomeIsTheOneOnScreenNotTheVisitedSection() {
        let homePath: [Route] = [.yearsAgoToday(dayKey: 1221, initialYear: nil), .allPhotos]
        // The pushed All photos on Home's stack takes the requests...
        #expect(AllPhotosView.isOnScreen(stackSection: .home, current: .home, path: homePath, pushed: true))
        // ...and the All photos section, kept alive under it, does not.
        #expect(!AllPhotosView.isOnScreen(stackSection: .allPhotos, current: .home, path: [], pushed: false))
    }

    @Test func allPhotosOverTheDaysPhotosIsOnScreen() {
        let path: [Route] = [
            .yearsAgoToday(dayKey: 1221, initialYear: nil), .yearsAgoTodayDay(dayKey: 1221, year: 2019), .allPhotos,
        ]
        #expect(AllPhotosView.isOnScreen(stackSection: .home, current: .home, path: path, pushed: true))
    }

    @Test func pushedAllPhotosStopsBeingOnScreenUnderAnotherPageOrSection() {
        #expect(
            !AllPhotosView.isOnScreen(
                stackSection: .home, current: .home,
                path: [.allPhotos, .settings], pushed: true))
        #expect(!AllPhotosView.isOnScreen(stackSection: .home, current: .people, path: [.allPhotos], pushed: true))
    }

    @Test func sectionRootIsOnScreenOnlyWithNothingPushed() {
        #expect(AllPhotosView.isOnScreen(stackSection: .allPhotos, current: .allPhotos, path: [], pushed: false))
        #expect(!AllPhotosView.isOnScreen(stackSection: .allPhotos, current: .allPhotos, path: [.trash], pushed: false))
        #expect(AllPhotosView.isOnScreen(stackSection: nil, current: .home, path: [], pushed: false))
    }
}

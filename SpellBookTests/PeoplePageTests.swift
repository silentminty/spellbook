import CoreGraphics
import Testing
@testable import SpellBook

struct PeoplePageTests {
    @Test func portraitSetsFaceSizeAndPositionWhenTheImageCanCoverTheViewport() {
        let face = CGRect(x: 0.4, y: 0.25, width: 0.1, height: 0.16)
        let viewport = CGSize(width: 360, height: 620)
        let frame = PeoplePortraitPlacement.frame(
            image: CGSize(width: 1200, height: 1000),
            viewport: viewport, face: face, eyes: nil)

        #expect(abs(frame.width * face.width - 120) < 0.001)
        #expect(abs(frame.minX + frame.width * face.midX - 180) < 0.001)
        #expect(abs(frame.minY + frame.height * face.midY - 620 * 0.38) < 0.001)
        #expect(frame.contains(CGRect(origin: .zero, size: viewport)))
    }

    @Test func aFaceNearTheEdgeNeverPullsTheImageOffTheViewport() {
        let viewport = CGSize(width: 720, height: 430)
        let frame = PeoplePortraitPlacement.frame(
            image: CGSize(width: 600, height: 900),
            viewport: viewport,
            face: CGRect(x: 0.83, y: 0.87, width: 0.15, height: 0.12),
            eyes: nil)

        #expect(frame.minX <= 0)
        #expect(frame.minY <= 0)
        #expect(frame.maxX >= viewport.width)
        #expect(frame.maxY >= viewport.height)
        #expect(abs(frame.maxY - viewport.height) < 0.001)
    }

    @Test func knownEyesRefineAlignmentWithinTheFaceBox() {
        let face = CGRect(x: 0.34, y: 0.31, width: 0.12, height: 0.16)
        let image = CGSize(width: 1000, height: 1000)
        let viewport = CGSize(width: 390, height: 620)
        let eyes = CGPoint(x: 0.41, y: 0.35)
        let frame = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: eyes)
        let outside = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: .zero)
        let boxOnly = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: nil)

        #expect(abs(frame.minX + frame.width * eyes.x - viewport.width / 2) < 0.001)
        #expect(frame.origin != boxOnly.origin)
        #expect(outside == boxOnly)
    }

    @Test func missingFaceFillsAndCentersAcross() {
        let frame = PeoplePortraitPlacement.frame(
            image: CGSize(width: 1000, height: 500),
            viewport: CGSize(width: 300, height: 400), face: nil, eyes: nil)

        #expect(frame == CGRect(x: -250, y: 0, width: 800, height: 400))
    }

    @Test func missingFaceInAWideFrameShowsTheUpperThirdNotTheMiddle() {
        // A portrait photo in a wide iPad frame: centering would show only the middle (neck and chest).
        let viewport = CGSize(width: 900, height: 550)
        let frame = PeoplePortraitPlacement.frame(
            image: CGSize(width: 600, height: 900),
            viewport: viewport, face: nil, eyes: nil)

        #expect(frame.width == 900)
        #expect(abs(frame.minY + frame.height / 3 - viewport.height * 0.38) < 0.001)
        #expect(frame.contains(CGRect(origin: .zero, size: viewport)))
    }

    @Test func aWholePhotoIsNeverCutAndSitsInTheMiddleOfItsBox() throws {
        let size = CGSize(width: 1180, height: 680)
        let layout = PeoplePortraitLayout.layout(isPad: true, size: size)
        #expect(layout == .beside)
        let box = try #require(layout.box(in: size, top: 24))
        #expect(CGRect(origin: .zero, size: size).contains(box))
        for image in [CGSize(width: 900, height: 1200), CGSize(width: 1200, height: 900)] {
            let frame = PeoplePortraitPlacement.whole(image: image, in: box)
            #expect(box.insetBy(dx: -0.001, dy: -0.001).contains(frame))
            #expect(abs(frame.width / frame.height - image.width / image.height) < 0.001)
            #expect(abs(frame.midX - box.midX) < 0.001 && abs(frame.midY - box.midY) < 0.001)
        }
    }

    @Test func onlyIPadsWithRoomShowTheWholePhoto() {
        #expect(PeoplePortraitLayout.layout(isPad: true, size: CGSize(width: 820, height: 1040)) == .above)
        #expect(PeoplePortraitLayout.layout(isPad: true, size: CGSize(width: 375, height: 900)) == .fill)
        #expect(PeoplePortraitLayout.layout(isPad: false, size: CGSize(width: 393, height: 700)) == .fill)
        #expect(PeoplePortraitLayout.fill.box(in: CGSize(width: 393, height: 700), top: 59) == nil)
    }

    @Test func theFullSizePhotoLoadsOnlyWhereThePreviewWouldStretch() {
        let preview = CGSize(width: 1080, height: 1440)
        let pixels = { (height: CGFloat) in
            PeoplePortraitPlacement.sharperPixels(
                preview: preview, frame: CGSize(width: height * 0.75, height: height), scale: 2)
        }
        #expect(pixels(700) == nil)
        #expect(pixels(1000) == 2000)
        #expect(pixels(1010) == 2400)
        #expect(pixels(4000) == 3200)
    }

    @Test func withKeepsPhotosShowingEveryPickAndOnlyKeepsExactlyThem() {
        func entry(_ id: String, month: Int, with others: Set<String>) -> PersonAsset {
            PersonAsset(
                asset: Asset(
                    id: id, fileCreatedAt: LocalClock.date(year: 2024, month: month, day: 1),
                    localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false),
                otherNamedPersonIDs: others)
        }
        let all = PersonTimeline(assets: [
            entry("alone", month: 1, with: []),
            entry("with-leo", month: 3, with: ["leo"]),
            entry("with-both", month: 7, with: ["leo", "maya"]),
            entry("with-maya", month: 7, with: ["maya"]),
        ])
        let leo = all.together(.init(ids: ["leo"]))
        #expect(leo.assets.map(\.id) == ["with-leo", "with-both"])
        #expect(leo.years.map(\.count) == [2])
        #expect(all.together(.init(ids: ["leo"], only: true)).assets.map(\.id) == ["with-leo"])
        #expect(all.together(.init(ids: ["maya", "leo"])).assets.map(\.id) == ["with-both"])
        #expect(all.together(.init(ids: ["maya", "leo"], only: true)).assets.map(\.id) == ["with-both"])
        #expect(all.together(.init()).assets.count == 4)
        #expect(all.together(.init(only: true)).assets.map(\.id) == ["alone"])
        #expect(all.together(.init(ids: ["nobody"])).assets.isEmpty)
        #expect(all.partners.map(\.id) == ["leo", "maya"])
    }

    @Test func portraitAndWallKeepTheSamePickInBothDirections() throws {
        let timeline = PersonTimeline(assets: [
            wallPhoto("early", year: 2017, day: 1),
            wallPhoto("newest", year: 2026, day: 2),
            wallPhoto("middle", year: 2024, day: 1),
            wallPhoto("late", year: 2026, day: 1),
        ])
        let gallery = PeopleWallGallery(timeline: timeline, height: 500)
        let selected = timeline.picks[1].photo
        let openingIndex = try #require(timeline.pickIndex(near: selected))
        let openingX = gallery.layout.frames[openingIndex].rect.midX

        #expect(gallery.frontPhoto(at: openingX)?.id == selected.id)
        // Move to a different frame in a zoomed wall. The shared state reports its center at 1×.
        let zoomed = gallery.layout.zoomed(2, height: 500)
        let front = try #require(gallery.frontPhoto(at: zoomed.frames[2].rect.midX / zoomed.scale))
        let returnIndex = try #require(timeline.pickIndex(near: front))
        #expect(timeline.picks[returnIndex].id == "late")
        #expect(gallery.layout.plaques.map(\.year) == [2017, 2024, 2026])
        #expect(gallery.scrub.runs.map(\.month) == [201703, 202403, 202603])
    }

    @Test func wallHangsFreshPicksForWithAndOnly() throws {
        let timeline = PersonTimeline(assets: [
            wallPhoto("alone", year: 2024, day: 1),
            wallPhoto("with", year: 2024, day: 2, partners: ["leo", "nana"]),
            wallPhoto("only", year: 2024, day: 3, partners: ["leo"]),
            wallPhoto("favorite", year: 2024, day: 4, favorite: true),
            wallPhoto("trashed", year: 2024, day: 5, partners: ["leo"], trashed: true),
            wallPhoto("video", year: 2026, day: 1, partners: ["leo"], video: true),
        ])
        let withLeo = timeline.together(.init(ids: ["leo"]))
        let onlyLeo = timeline.together(.init(ids: ["leo"], only: true))
        let withWall = PeopleWallGallery(timeline: withLeo, height: 500)
        let onlyWall = PeopleWallGallery(timeline: onlyLeo, height: 500)

        #expect(timeline.picks.map(\.id) == ["only", "favorite"])
        #expect(withWall.layout.frames.map(\.assetID) == ["with", "only"])
        #expect(onlyWall.layout.frames.map(\.assetID) == ["only"])
        #expect(withLeo.assets.map(\.id) == ["with", "only", "video"])
        let oldFront = try #require(withWall.frontPhoto(at: withWall.layout.frames[0].rect.midX))
        let newIndex = try #require(onlyLeo.pickIndex(near: oldFront))
        #expect(onlyWall.photos[newIndex].id == "only")
    }

    @Test func wallSubtitleCountsPicksAndUsesTheirYearRange() {
        let timeline = PersonTimeline(assets: [
            wallPhoto("early", year: 2017, day: 1, partners: ["leo"]),
            wallPhoto("newest", year: 2026, day: 1),
            wallPhoto("video", year: 2027, day: 1, video: true),
        ])

        #expect(timeline.wallSubtitle == "2 portraits on the wall · 2017 to 2026")
        #expect(timeline.together(.init(ids: ["leo"])).wallSubtitle == "1 portrait on the wall · 2017")
    }

    @Test func videoOnlyAndEmptyTimelinesHaveNoWallSwitch() {
        let video = wallPhoto("video", year: 2026, day: 1, video: true)
        let timeline = PersonTimeline(assets: [video])

        #expect(timeline.wallSubtitle == nil)
        #expect(timeline.pickIndex(near: video) == nil)
        #expect(PersonTimeline(assets: []).wallSubtitle == nil)
    }

    private func wallPhoto(
        _ id: String, year: Int, day: Int, partners: Set<String> = [],
        favorite: Bool = false, trashed: Bool = false, video: Bool = false
    ) -> PersonAsset {
        PersonAsset(
            asset: Asset(
                id: id, fileCreatedAt: LocalClock.date(year: year, month: 3, day: day),
                localOffsetHours: 0, isImage: !video, ratio: 1,
                isFavorite: favorite, isTrashed: trashed), otherNamedPersonIDs: partners)
    }

    @Test func portraitStripWidensTheFocusedSliceAndFillsTheWidth() {
        let widths = PeopleOverTimeCard.sliceWidths(count: 5, total: 330, focus: 2)
        #expect(abs(widths.reduce(0, +) - 330) < 0.001)
        #expect(widths[2] == widths.max())
        #expect(abs(widths[2] / widths[0] - 2.6) < 0.001)
        #expect(PeopleOverTimeCard.sliceWidths(count: 1, total: 160, focus: 0) == [160])
        #expect(PeopleOverTimeCard.sliceWidths(count: 0, total: 160, focus: 0).isEmpty)
    }

    @Test func portraitPrefersFavoritesThenFewerPeopleThenNewer() {
        func entry(_ id: String, day: Int, favorite: Bool = false, others: Set<String> = [], video: Bool = false)
            -> PersonAsset
        {
            PersonAsset(
                asset: Asset(
                    id: id, fileCreatedAt: LocalClock.date(year: 2026, month: 3, day: day),
                    localOffsetHours: 0, isImage: !video, ratio: 1, isFavorite: favorite, isTrashed: false),
                otherNamedPersonIDs: others)
        }
        let group = entry("group", day: 9, others: ["a", "b"])
        let alone = entry("alone", day: 2)
        let newerAlone = entry("newer-alone", day: 5)
        let video = entry("video", day: 10, favorite: true, video: true)
        #expect(PeopleStore.portraitPick([group, alone, newerAlone, video])?.id == "newer-alone")
        #expect(
            PeopleStore.portraitPick([group, alone, entry("fav-group", day: 1, favorite: true, others: ["a"])])?.id
                == "fav-group")
        #expect(PeopleStore.portraitPick([video]) == nil)
    }

    @Test func filterNamesReadNaturally() {
        #expect(PeopleNames.with("Maya", [], only: false) == "Maya")
        #expect(PeopleNames.with("Maya", [], only: true) == "Only Maya")
        #expect(PeopleNames.with("Maya", ["Leo"], only: false) == "Maya with Leo")
        #expect(PeopleNames.with("Maya", ["Leo", "Nana", "Sam"], only: false) == "Maya with Leo, Nana & Sam")
        #expect(PeopleNames.with("Maya", ["Leo"], only: true) == "Only Maya & Leo")
    }

    @Test func openingAPersonPushesTheirPageInsteadOfSwitchingSection() {
        let router = Router()
        router.go(.allPhotos)
        router.openPeople("maya")
        #expect(router.section == .allPhotos)
        #expect(router.paths[.allPhotos] == [.people("maya")])
        #expect(router.peopleFocus == nil)

        // A People page already on top switches person instead of stacking another.
        router.openPeople("leo")
        #expect(router.paths[.allPhotos] == [.people("maya")])
        #expect(router.peopleFocus == "leo")
    }

    @Test func monthSlotsCoverTheWholeYear() {
        let photo = PersonAsset(
            asset: Asset(
                id: "march", fileCreatedAt: LocalClock.date(year: 2024, month: 3, day: 9),
                localOffsetHours: 0, isImage: true, ratio: 1,
                isFavorite: false, isTrashed: false))
        let slots = PersonTimeline(assets: [photo]).monthSlots(in: 2024)

        #expect(slots.map(\.key) == (1...12).map { 202400 + $0 })
        #expect(slots.compactMap { $0.month?.id } == [202403])
    }

    @Test func theHomeRowMakesRoomForWhoeverWasJustOpen() {
        let people = (1...6).map { PersonInfo(id: String($0), name: "Person \($0)", assetCount: 10 - $0) }
        func row(_ lastSeen: String?) -> [String] {
            PeopleOverTimeCard.strip(people, limit: 4, lastSeen: lastSeen).map(\.id)
        }
        #expect(row(nil) == ["1", "2", "3", "4"])
        #expect(row("2") == ["1", "2", "3", "4"])
        #expect(row("6") == ["1", "2", "3", "6"])
        #expect(row("gone") == ["1", "2", "3", "4"])
    }

    @Test func recentsStartWithRankedPeopleAndSkipPeopleNoLongerNamed() {
        let people = (1...6).map { PersonInfo(id: String($0), name: "Person \($0)", assetCount: 10 - $0) }

        #expect(PeopleRecents.row(named: people, recentIDs: []).map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(
            PeopleRecents.row(named: people, recentIDs: ["6", "removed", "3"]).map(\.id) == ["6", "3", "1", "2", "4"])
    }
}

import Foundation
import Testing
@testable import immich_native

/// Photos named by their position, one an hour, newest first.
private func photos(_ range: Range<Int>) -> [Asset] {
    range.map { number in
        Asset(
            id: "\(number)", fileCreatedAt: Date(timeIntervalSince1970: 2_000_000_000 - Double(number) * 3600),
            localOffsetHours: 0, isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
    }
}

private func viewer(_ count: Int, at index: Int) -> ViewerPages {
    ViewerPages(photos: ViewerPhotos(photos(0..<count)), index: index)
}

/// What must hold after any change: the window has the photo on screen, and enough around it.
private func expectSound(_ pages: ViewerPages, sourceLocation: SourceLocation = #_sourceLocation) {
    let window = pages.window
    #expect(window.contains(pages.index), sourceLocation: sourceLocation)
    #expect(window.lowerBound >= 0 && window.upperBound <= pages.photos.count, sourceLocation: sourceLocation)
    #expect(window.count <= 2 * ViewerPages.reach + 1, sourceLocation: sourceLocation)
    #expect(
        window.lowerBound == 0 || pages.index - window.lowerBound >= ViewerPages.margin, sourceLocation: sourceLocation)
    #expect(
        window.upperBound == pages.photos.count || window.upperBound - 1 - pages.index >= ViewerPages.margin,
        sourceLocation: sourceLocation)
    #expect(pages.nearby == pages.photos[window], sourceLocation: sourceLocation)
}

struct ViewerPhotosTests {
    private let list = ViewerPhotos(months: [photos(0..<3), [], photos(3..<4), photos(4..<10), []])

    @Test func positionsRunThroughAllMonths() {
        #expect(list.count == 10)
        #expect((0..<10).map { list[safe: $0]?.id } == (0..<10).map { "\($0)" })
        #expect(list[safe: -1] == nil)
        #expect(list[safe: 10] == nil)
        #expect(list[2..<5].map(\.id) == ["2", "3", "4"])
    }

    @Test func aPhotoIsFoundFromAnyStart() {
        for start in [-5, 0, 4, 9, 50] {
            #expect((0..<10).map { list.index(of: "\($0)", near: start) } == Array(0..<10))
        }
        #expect(list.index(of: "gone", near: 4) == nil)
    }

    @Test func theSearchStopsAtItsDistance() {
        #expect(list.index(of: "7", near: 4, within: 3) == 7)
        #expect(list.index(of: "8", near: 4, within: 3) == nil)
    }

    @Test func aPhotoIsFoundWithoutAStart() {
        for (position, photo) in photos(0..<10).enumerated() { #expect(list.index(of: photo) == position) }
        #expect(list.index(of: photos(20..<21)[0]) == nil)
    }

    @Test func aPhotoIsFoundInAListThatIsNotSortedByTime() {
        let shuffled = photos(0..<4) + photos(8..<9) + photos(4..<8)
        #expect(ViewerPhotos(shuffled).index(of: shuffled[4]) == 4)
        #expect(ViewerPhotos(months: [photos(5..<9), photos(0..<5)]).index(of: photos(2..<3)[0]) == 6)
    }

    @Test func removingMovesTheRestUp() {
        var list = list
        list.remove(at: 3)
        #expect(list.count == 9)
        #expect(list[0..<9].map(\.id) == ["0", "1", "2", "4", "5", "6", "7", "8", "9"])
        #expect(list.index(of: "9", near: 0) == 8)
        list.remove(at: 9)
        #expect(list.count == 9)
    }

    @Test func onlyTheSameEditionIsEqual() {
        var changed = list
        #expect(changed == list)
        changed.remove(at: 0)
        #expect(changed != list)
        #expect(ViewerPhotos(photos(0..<2)) != ViewerPhotos(photos(0..<2)))
    }

    @Test func anEmptyListHasNothing() {
        let empty = ViewerPhotos([])
        #expect(empty.isEmpty)
        #expect(empty[safe: 0] == nil)
        #expect(empty.index(of: "0", near: 0) == nil)
        #expect(empty.index(of: photos(0..<1)[0]) == nil)
    }
}

struct ViewerPagesTests {
    @Test func theWindowReachesTheSameWayOnBothSides() {
        #expect(viewer(1000, at: 500).window == 400..<601)
        #expect(viewer(1000, at: 0).window == 0..<101)
        #expect(viewer(1000, at: 999).window == 899..<1000)
        #expect(viewer(5, at: 2).window == 0..<5)
        #expect(viewer(1, at: 0).window == 0..<1)
    }

    @Test func aPositionOutsideTheListIsBroughtIn() {
        #expect(viewer(3, at: 7).index == 2)
        #expect(viewer(3, at: -1).index == 0)
        #expect(viewer(0, at: 0).current == nil)
    }

    @Test func theWindowStaysUntilFewPhotosAreLeft() {
        var pages = viewer(1000, at: 500)
        pages.select(550)
        #expect(pages.window == 400..<601)
        pages.select(551)
        #expect(pages.window == 451..<652)
        pages.select(501)
        #expect(pages.window == 451..<652)
        pages.select(500)
        #expect(pages.window == 400..<601)
    }

    @Test func pagingThroughEverythingBothWaysNeverRunsOut() {
        var pages = viewer(450, at: 200)
        for position in Array(200..<450) + (0..<450).reversed() {
            pages.select(id: "\(position)")
            #expect(pages.index == position)
            #expect(pages.current?.id == "\(position)")
            expectSound(pages)
        }
    }

    @Test func aFarJumpTakesTheWindowAlong() {
        var pages = viewer(1000, at: 500)
        pages.select(900)
        #expect(pages.current?.id == "900")
        expectSound(pages)
    }

    @Test func anUnknownPhotoOrPositionChangesNothing() {
        var pages = viewer(1000, at: 500)
        pages.select(id: "gone")
        pages.select(id: "900")
        pages.select(-1)
        pages.select(1000)
        #expect(pages.index == 500)
        #expect(pages.window == 400..<601)
    }

    @Test func deletingShowsTheNextPhoto() {
        var pages = viewer(1000, at: 500)
        for next in 501...620 {
            let removed = pages.remove(id: "\(next - 1)")
            #expect(removed)
            #expect(pages.index == 500)
            #expect(pages.current?.id == "\(next)")
            expectSound(pages)
        }
    }

    @Test func deletingTheLastPhotoShowsTheOneBefore() {
        var pages = viewer(300, at: 299)
        for last in (100..<300).reversed() {
            let removed = pages.remove(id: "\(last)")
            #expect(removed)
            #expect(pages.current?.id == "\(last - 1)")
            expectSound(pages)
        }
    }

    @Test func deletingTheFirstPhotoStaysAtTheStart() {
        var pages = viewer(300, at: 0)
        let removed = pages.remove(id: "0")
        #expect(removed)
        #expect(pages.index == 0)
        #expect(pages.current?.id == "1")
        expectSound(pages)
    }

    @Test func deletingTheOnlyPhotoLeavesNothing() {
        var pages = viewer(1, at: 0)
        let removed = pages.remove(id: "0")
        #expect(removed)
        #expect(pages.photos.isEmpty)
        #expect(pages.current == nil)
        #expect(pages.window.isEmpty && pages.nearby.isEmpty)
        let again = pages.remove(id: "0")
        #expect(!again)
    }

    /// The question about the copy on the phone takes a moment, and people page on meanwhile.
    @Test func deletingAnotherPhotoKeepsTheOneOnScreen() {
        for other in [0, 399, 400, 499, 501, 600, 601, 999] {
            var pages = viewer(1000, at: 500)
            let removed = pages.remove(id: "\(other)")
            #expect(removed)
            #expect(pages.current?.id == "500")
            #expect(pages.index == (other < 500 ? 499 : 500))
            expectSound(pages)
        }
    }

    @Test func aLongerListKeepsThePhotoOnScreen() {
        var pages = ViewerPages(photos: ViewerPhotos(photos(300..<310)), index: 4)
        let replaced = pages.replace(with: ViewerPhotos(months: [photos(0..<250), photos(250..<800)]))
        #expect(replaced)
        #expect(pages.index == 304)
        #expect(pages.current?.id == "304")
        expectSound(pages)
    }

    @Test func aListWithoutThePhotoIsNotTakenOver() {
        var pages = viewer(10, at: 4)
        let replaced = pages.replace(with: ViewerPhotos(photos(20..<90)))
        #expect(!replaced)
        #expect(pages.photos.count == 10)
        #expect(pages.current?.id == "4")
    }
}

struct ViewerPagesRemovalTests {
    @Test func severalPhotosGoInOneStepAndTheCurrentOneStays() {
        var pages = viewer(400, at: 200)
        pages.remove(["3", "199", "201", "gone"])
        #expect(pages.current?.id == "200")
        #expect(pages.index == 198)
        #expect(pages.photos.count == 397)
        expectSound(pages)
    }

    @Test func theNextPhotoThatStaysTakesItsPlace() {
        var pages = viewer(10, at: 4)
        pages.remove(["4", "5"])
        #expect(pages.current?.id == "6")

        var last = viewer(3, at: 2)
        last.remove(["2"])
        #expect(last.current?.id == "1")

        var only = viewer(1, at: 0)
        only.remove(["0"])
        #expect(only.photos.isEmpty && only.current == nil)
    }

    @Test func nothingToRemoveKeepsTheList() {
        var pages = viewer(10, at: 4)
        let before = pages.photos
        pages.remove([])
        pages.remove(["gone"])
        #expect(pages.photos == before && pages.index == 4)
    }
}

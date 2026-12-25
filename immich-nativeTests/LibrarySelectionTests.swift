import Testing
import UIKit
@testable import immich_native

struct LibraryTileStyleTests {
    @MainActor @Test func radiusAndBadgesFollowTheLevel() {
        #expect(LibraryTileStyle.style(for: .days) == LibraryTileStyle(radius: 14, showsBadges: true))
        #expect(LibraryTileStyle.style(for: .months) == LibraryTileStyle(radius: 4, showsBadges: true))
        #expect(LibraryTileStyle.style(for: .years) == LibraryTileStyle(radius: 3, showsBadges: false))
    }

    @Test func badgesNeedAWideEnoughTile() {
        let style = LibraryTileStyle(radius: 4, showsBadges: true)
        #expect(style.badgesVisible(side: 56))
        #expect(!style.badgesVisible(side: 55.5))
        #expect(!LibraryTileStyle(radius: 3, showsBadges: false).badgesVisible(side: 200))
    }

    @Test func selectionMarkScalesWithTheTileUpTo22() {
        #expect(LibraryTileStyle.markSize(side: 40) == 40 * 0.28)
        #expect(LibraryTileStyle.markSize(side: 200) == 22)
    }
}

struct PinchSelectionRulesTests {
    @Test func selectAllIsHiddenOutsideSelectModeAndForEmptySections() {
        #expect(LibrarySelectAllState.of(ids: ["a", "b"], selecting: false, isSelected: { _ in true }) == .hidden)
        #expect(LibrarySelectAllState.of(ids: [String](), selecting: true, isSelected: { _ in true }) == .hidden)
    }

    @Test func selectAllBecomesDeselectOnlyWhenEveryPhotoIsSelected() {
        let selected: Set<String> = ["a", "b"]
        #expect(
            LibrarySelectAllState.of(ids: ["a", "b", "c"], selecting: true, isSelected: selected.contains) == .selectAll
        )
        #expect(LibrarySelectAllState.of(ids: ["a", "b"], selecting: true, isSelected: selected.contains) == .deselect)
    }

    @Test func selectAllStopsAtTheFirstUnselectedPhoto() {
        var asked = 0
        let state = LibrarySelectAllState.of(ids: ["a", "b", "c", "d"], selecting: true) { _ in
            asked += 1; return false
        }
        #expect(state == .selectAll)
        #expect(asked == 1)
    }

    @Test func selectionDiffNamesEveryPhotoThatFlipped() {
        #expect(LibrarySelectionDiff.changed(from: ["a", "b"], to: ["b", "c"]) == ["a", "c"])
        #expect(LibrarySelectionDiff.changed(from: ["a"], to: ["a"]).isEmpty)
        #expect(LibrarySelectionDiff.changed(from: [], to: ["a", "b"]) == ["a", "b"])
    }

    @Test func onlyHorizontalDragsPaint() {
        #expect(LibraryDragSelect.startsPainting(translation: CGPoint(x: 12, y: 3)))
        #expect(LibraryDragSelect.startsPainting(translation: CGPoint(x: -12, y: 3)))
        #expect(!LibraryDragSelect.startsPainting(translation: CGPoint(x: 3, y: 12)))
        #expect(!LibraryDragSelect.startsPainting(translation: CGPoint(x: 5, y: 5)))
    }
}

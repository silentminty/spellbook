#if DEBUG
import Testing
import UIKit
@testable import immich_native

struct PinchTileStyleTests {
    @MainActor @Test func radiusAndBadgesFollowTheLevel() {
        #expect(PinchTileStyle.style(for: .days) == PinchTileStyle(radius: 14, showsBadges: true))
        #expect(PinchTileStyle.style(for: .months) == PinchTileStyle(radius: 4, showsBadges: true))
        #expect(PinchTileStyle.style(for: .years) == PinchTileStyle(radius: 3, showsBadges: false))
    }

    @Test func badgesNeedAWideEnoughTile() {
        let style = PinchTileStyle(radius: 4, showsBadges: true)
        #expect(style.badgesVisible(side: 56))
        #expect(!style.badgesVisible(side: 55.5))
        #expect(!PinchTileStyle(radius: 3, showsBadges: false).badgesVisible(side: 200))
    }

    @Test func selectionMarkScalesWithTheTileUpTo22() {
        #expect(PinchTileStyle.markSize(side: 40) == 40 * 0.28)
        #expect(PinchTileStyle.markSize(side: 200) == 22)
    }
}

struct PinchSelectionRulesTests {
    @Test func selectAllIsHiddenOutsideSelectModeAndForEmptySections() {
        #expect(PinchSelectAllState.of(ids: ["a", "b"], selecting: false, isSelected: { _ in true }) == .hidden)
        #expect(PinchSelectAllState.of(ids: [String](), selecting: true, isSelected: { _ in true }) == .hidden)
    }

    @Test func selectAllBecomesDeselectOnlyWhenEveryPhotoIsSelected() {
        let selected: Set<String> = ["a", "b"]
        #expect(PinchSelectAllState.of(ids: ["a", "b", "c"], selecting: true, isSelected: selected.contains) == .selectAll)
        #expect(PinchSelectAllState.of(ids: ["a", "b"], selecting: true, isSelected: selected.contains) == .deselect)
    }

    @Test func selectAllStopsAtTheFirstUnselectedPhoto() {
        var asked = 0
        let state = PinchSelectAllState.of(ids: ["a", "b", "c", "d"], selecting: true) { _ in asked += 1; return false }
        #expect(state == .selectAll)
        #expect(asked == 1)
    }

    @Test func selectionDiffNamesEveryPhotoThatFlipped() {
        #expect(PinchSelectionDiff.changed(from: ["a", "b"], to: ["b", "c"]) == ["a", "c"])
        #expect(PinchSelectionDiff.changed(from: ["a"], to: ["a"]).isEmpty)
        #expect(PinchSelectionDiff.changed(from: [], to: ["a", "b"]) == ["a", "b"])
    }

    @Test func onlyHorizontalDragsPaint() {
        #expect(PinchDragSelect.startsPainting(translation: CGPoint(x: 12, y: 3)))
        #expect(PinchDragSelect.startsPainting(translation: CGPoint(x: -12, y: 3)))
        #expect(!PinchDragSelect.startsPainting(translation: CGPoint(x: 3, y: 12)))
        #expect(!PinchDragSelect.startsPainting(translation: CGPoint(x: 5, y: 5)))
    }
}
#endif

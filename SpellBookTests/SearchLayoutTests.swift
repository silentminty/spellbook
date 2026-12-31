import CoreGraphics
import Foundation
import Testing
@testable import SpellBook

struct SearchLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat, regular: Bool = true, searching: Bool = true)
        -> SearchLayout
    {
        let sheet = SearchSheet(page: height - 44, topInset: 24, bottomInset: 20, header: 112, width: width)
        return SearchLayout(sheet: sheet, regular: regular, searching: searching, fieldHeight: 54)
    }

    @Test func onlyWideRegularLandscapeWindowsPutPhotosBesideTheBubbles() {
        for (w, h): (CGFloat, CGFloat) in [(1032, 1376), (744, 1133), (999, 700), (1000, 1000)] {
            let page = layout(w, h)
            #expect(!page.beside && page.panel == nil)
        }
        #expect(!layout(1180, 820, regular: false).beside)
        #expect(layout(1000, 999).beside)
    }

    @Test func thePanelLeavesTheBubblesAndFieldTheirOwnColumn() throws {
        for (w, h): (CGFloat, CGFloat) in [(1000, 700), (1133, 744), (1180, 820), (1194, 834), (1376, 1032)] {
            let safe = CGRect(x: 0, y: 0, width: w, height: h - 44)
            let start = layout(w, h, searching: false)
            #expect(start.beside && start.panel == nil)
            #expect(start.field.midX == safe.midX && start.field.width == 560)
            let split = layout(w, h)
            let panel = try #require(split.panel)
            #expect(panel.minX == (w * 0.42).rounded() && panel.minX >= 400)
            #expect(panel.minY == 16 && panel.maxY == safe.maxY - 16 && panel.maxX == w - 16)
            #expect(split.field.midX == panel.minX / 2)
            for page in [start, split] {
                #expect(safe.contains(page.bubbles) && safe.contains(page.field))
                #expect(page.bubbles.minX >= 8 && page.field.minX >= 14)
                #expect(page.bubbles.maxY <= page.field.minY && page.field.maxY == safe.maxY - 8)
            }
            #expect(split.bubbles.maxX <= panel.minX - 8 && split.field.maxX <= panel.minX - 14)
            if w == 1180 {
                #expect(SearchPhotoGrid(width: panel.width - 32, regular: true).columns == 4)
            }
        }
    }

    @Test func theLeftColumnHasRoomForThirteenBubbles() {
        let sizes: [CGFloat] = [132, 140, 112, 108, 112, 96, 88, 92, 88, 108, 100, 96, 96, 88, 88, 88, 88, 96]
        let room = layout(1180, 820).bubbles
        let spots = SearchBubbleLayout.place(sizes, width: room.width, height: room.height, grow: true)
        #expect(spots.count >= 13)
    }

    @Test func onlyWhatsOnTheBoardCanStandInForAChip() {
        let text = "maya lisbon june 2025 beach dog"
        let parsed = QueryParser(
            people: [(id: "maya", name: "Maya")], cities: ["Lisbon"], countries: [],
            firstYear: 2020, now: LocalClock.date(year: 2026, month: 12, day: 26)
        ).parse(text)
        let selections = SearchSelection.read(text, chips: parsed.chips, remainder: parsed.remainder)
        let visible = [
            SearchBubble(kind: .person(id: "maya"), label: "Maya", words: "maya", size: 100),
            SearchBubble(kind: .year, label: "2025", words: "2025", size: 96),
            SearchBubble(kind: .look, label: "Beach", words: "beach", size: 96),
        ]
        let board = SearchBubbleBoard(visible, space: .init(width: 480, height: 540, textScale: 1)) { _ in true }
        let chips = SearchSelection.besideChips(
            selections, board: board, chips: parsed.chips, remainder: parsed.remainder)
        #expect(chips.map(\.phrase).contains("Lisbon"))
        #expect(chips.contains { $0.phrase.contains("june") })
        #expect(chips.contains { $0.phrase.contains("dog") })
        #expect(!chips.contains { $0.phrase == "Maya" || $0.phrase == "beach" })
        #expect(
            SearchSelection.besideChips(selections, board: nil, chips: parsed.chips, remainder: parsed.remainder)
                == selections)
    }

    @Test func changingColumnsKeepsTheSamePhotoInTheFirstVisibleRow() {
        let ids = (0..<100).map(String.init)
        let panel = SearchPhotoGrid(width: 636, regular: true)
        let sheet = SearchPhotoGrid(width: 788, regular: true)
        let step = panel.side + SearchPhotoGrid.spacing
        let place = SearchPlace(offset: 600 + step * 5.5, full: 0, grid: panel, gridTop: -step * 5.5, ids: ids)
        let target = place.target(full: 550, grid: sheet, gridStart: 1250, ids: ids)
        // Index 25 is in row 3 under the seven leading tiles in the sheet.
        #expect(target == 1250 + 3.5 * (sheet.side + SearchPhotoGrid.spacing))
        let top = SearchPlace(offset: 0, full: 0, grid: panel, gridTop: 600, ids: ids)
        #expect(top.target(full: 550, grid: sheet, gridStart: 1250, ids: ids) == 550)
        let folded = SearchPlace(offset: 0, full: 550, grid: sheet, gridTop: 1250, ids: ids)
        #expect(folded.target(full: 0, grid: panel, gridStart: 600, ids: ids) == 0)
    }
}

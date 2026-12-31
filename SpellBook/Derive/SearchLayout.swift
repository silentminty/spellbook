import CoreGraphics
import Foundation

/// Frames inside the safe area, measured without the keyboard.
nonisolated struct SearchLayout: Equatable, Sendable {
    let beside: Bool
    let bubbles: CGRect
    let field: CGRect
    let panel: CGRect?

    init(sheet: SearchSheet, regular: Bool, searching: Bool, fieldHeight: CGFloat) {
        beside = regular && sheet.width >= 1000 && sheet.width > sheet.screen
        let split = beside && searching
        let left = split ? max(400, (sheet.width * 0.42).rounded()) : sheet.width
        let width = min(regular ? 560 : left, max(0, left - 28))
        field = CGRect(x: (left - width) / 2, y: sheet.page - 8 - fieldHeight, width: width, height: fieldHeight)
        panel = split ? CGRect(x: left, y: 16, width: sheet.width - left - 16, height: max(0, sheet.page - 32)) : nil
        let height: CGFloat
        if split {
            // One line of chips can come and go without moving the bubbles.
            height = max(0, field.minY - sheet.header - 68)
        } else if searching {
            height = sheet.bubbles
        } else {
            let available = sheet.page - sheet.header - fieldHeight - (regular ? 112 : 100)
            height = beside ? max(0, available) : max(340, available)
        }
        bubbles = CGRect(x: 8, y: sheet.header, width: max(0, left - 16), height: height)
    }
}

extension SearchSelection {
    /// A chip can go only if a visible bubble accounts for all its words. For instance, a year
    /// bubble alone can't take "June 2025" out of the field.
    nonisolated static func besideChips(
        _ selections: [Self], board: SearchBubbleBoard?, chips: [SearchChip], remainder: String
    ) -> [Self] {
        let phrases = board?.slots.compactMap { $0.bubble?.phrase(in: chips, remainder: remainder) } ?? []
        return selections.filter { selection in
            var left = selection.phrase
            for phrase in phrases { left = SearchBubble.removing(phrase, from: left) }
            return !left.isEmpty
        }
    }
}

/// A row's first photo survives a change of column count. Above the grid, keep the distance
/// from the start of the results, independently of the sheet's travel.
nonisolated struct SearchPlace: Equatable, Sendable {
    let offset: CGFloat
    let full: CGFloat
    let grid: SearchPhotoGrid
    let rowPhoto: String?
    let fraction: CGFloat

    init(offset: CGFloat, full: CGFloat, grid: SearchPhotoGrid, gridTop: CGFloat, ids: [String]) {
        self.offset = offset
        self.full = full
        self.grid = grid
        let rows = max(0, -gridTop) / (grid.side + SearchPhotoGrid.spacing)
        let index = grid.topCount + Int(rows) * grid.columns
        rowPhoto = gridTop <= 0 && ids.indices.contains(index) ? ids[index] : nil
        fraction = rows - floor(rows)
    }

    func target(full: CGFloat, grid: SearchPhotoGrid, gridStart: CGFloat, ids: [String]) -> CGFloat {
        if self.full == full && self.grid == grid { return offset }
        if self.full > 0 && offset < self.full - 16 { return 0 }
        if let rowPhoto, let index = ids.firstIndex(of: rowPhoto) {
            let row = max(0, index - grid.topCount) / grid.columns
            return gridStart + (CGFloat(row) + fraction) * (grid.side + SearchPhotoGrid.spacing)
        }
        return full + max(0, offset - self.full)
    }
}

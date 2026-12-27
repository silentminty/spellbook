import SwiftUI

/// The delayed name observes the lamp independently from the board.
struct TableName: View {
    let layout: SpellTable.Layout
    let pad: PadTable?
    let light: TableLight
    let width: CGFloat
    let hidden: Bool
    let empty: Bool
    let titleSize: CGFloat
    let lineSize: CGFloat
    let title: (TableObject) -> String
    let line: (TableObject) -> String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var textGrowth: CGFloat { min(titleSize, 34) / 18 }
    private var named: TableObject? { hidden ? nil : light.named }

    /// The awake object's name under it, with a faint shadow so it reads over another object.
    var body: some View {
        ZStack {
            // An empty pile says "No photos yet" itself.
            if let named, let place = layout.place(of: named), !(named == .today && empty) {
                let gap: CGFloat = named == .today ? -4 : 8
                // Kept on the screen when the object is near an edge: it moves over rather than get too narrow.
                let fits = max(
                    min(120, width - 12), min(width - 12, 2 * min(place.center.x, width - place.center.x) - 12))
                // Larger text needs more, wherever the object lies.
                let wanted = textGrowth > 1.01 ? max(fits, min(width - 12, 180 * textGrowth)) : fits
                let room = min(wanted, max(1, (pad?.safe.width ?? width) - 12))
                let left = pad?.safe.minX ?? 0
                let right = pad?.safe.maxX ?? width
                let x = min(right - room / 2 - 6, max(left + room / 2 + 6, place.center.x))
                VStack(spacing: 0) {
                    Text(title(named)).font(.system(size: min(titleSize, 34), weight: .medium)).tracking(-0.2)
                    if let line = line(named) {
                        Text(line).font(.system(size: min(lineSize, 26))).tabular()
                    }
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                .frame(width: room, height: 44 * textGrowth, alignment: .top)
                .position(
                    x: x,
                    y: pad?.nameY(place, height: 44 * textGrowth, gap: gap)
                        ?? (place.center.y + place.size.height / 2 + gap + 22 * textGrowth)
                )
                .id(named)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: named == nil ? 0.15 : 0.2), value: named)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(100)
    }

}

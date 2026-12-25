import SwiftUI

/// All photos as a box of prints, newest in front, each with its year on a tab. Nothing moves.
/// Drawn on a 180 × 150 sheet, scaled to `size`.
struct TableBox: View {
    /// The newest photo of up to three years, newest first.
    let covers: [Asset]
    let size: CGSize
    let awake: Bool

    /// Where the three labeled prints stand, back to front.
    private static let slots: [(print: CGFloat, tab: CGFloat)] = [(38, 30), (55, 76), (72, 122)]

    var body: some View {
        let unit = min(size.width / 180, size.height / 150)
        ZStack(alignment: .topLeading) {
            part(4, 14, 172, 130, unit) {
                RoundedRectangle(cornerRadius: 8 * unit).fill(Color(hex: 0x2F4A56))
                    .background { TableShadow(drop: awake ? 16 : 8) }
            }
            part(12, 22, 156, 114, unit) { RoundedRectangle(cornerRadius: 4 * unit).fill(Color(hex: 0x111A20)) }
            // The unlabeled print at the very back.
            part(18, 24, 144, 60, unit) { Color(hex: 0xB9B2A4) }
            // Fewer than three years leave the back places empty.
            ForEach(Array(covers.prefix(3).enumerated().reversed()), id: \.element.id) { index, cover in
                let slot = Self.slots[2 - index]
                part(18, slot.print, 144, 60, unit) { Color(hex: 0xF7F3EA) }
                part(21, slot.print + 3, 138, 60, unit) {
                    AssetImage(id: cover.id, thumbhash: cover.thumbhash)
                }
            }
            ForEach(Array(covers.prefix(3).enumerated()), id: \.element.id) { index, cover in
                let slot = Self.slots[2 - index]
                part(slot.tab, slot.print - 15, 34, 15, unit) {
                    Text(String(LocalClock.year(cover.localDate)))
                        .font(.system(size: 11 * unit, weight: .bold))
                        .foregroundStyle(Color(hex: 0x2A1C08))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(hex: 0xE9B44C))
                }
            }
            part(4, 112, 172, 32, unit) {
                UnevenRoundedRectangle(bottomLeadingRadius: 8 * unit, bottomTrailingRadius: 8 * unit).fill(
                    Color(hex: 0x3B5C6A))
            }
            part(58, 119, 64, 17, unit) { RoundedRectangle(cornerRadius: 3 * unit).fill(Color(hex: 0xF2EADB)) }
            part(66, 126.5, 48, 2, unit) { Color(hex: 0x8A7A62) }
        }
        .frame(width: 180 * unit, height: 150 * unit, alignment: .topLeading)
    }

    /// One piece of the drawing, at its place on the sheet.
    private func part(
        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ unit: CGFloat,
        @ViewBuilder _ content: () -> some View
    ) -> some View {
        content()
            .frame(width: width * unit, height: height * unit)
            .offset(x: x * unit, y: y * unit)
    }
}

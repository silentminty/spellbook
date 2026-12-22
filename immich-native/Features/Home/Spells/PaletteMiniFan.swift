import SwiftUI

/// A small, read-only fan of the year's 12 month chips: the Home card's art and the image the page shares.
/// The chips hang from a pivot at the top center, like the page's fan, and look the same.
struct PaletteMiniFan: View {
    let page: SpellPalette?
    /// The chip lifted a little out of the fan (zero-based month), if any.
    var current: Int?
    var size: CGSize
    /// 0 = stacked on the pivot, 1 = fanned out.
    var spread = 1.0
    /// Colors to paint the chips with when there is no year yet (Arrange's preview); each chip takes three, rotating through them.
    var sample: [UInt32] = []

    private let tipsHeight: CGFloat = 8

    var body: some View {
        let layout = Layout(size: size)
        ZStack(alignment: .topLeading) {
            ForEach(0..<12, id: \.self) { index in
                if index != current { chip(index, layout: layout) }
            }
            if let current { chip(current, layout: layout, lifted: true) }
            Circle()
                .fill(Color(hex: 0xEFE1C9))
                .frame(width: 7, height: 7)
                .overlay { Circle().strokeBorder(.black.opacity(0.55), lineWidth: 2) }
                .position(layout.pivot)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func chip(_ index: Int, layout: Layout, lifted: Bool = false) -> some View {
        let angle = layout.angle(for: index) * spread
        let colors = painted(index)?.standout.colors ?? sampleColors(index)
        let label = LocalClock.calendar.shortMonthSymbols[index].uppercased()
        let distance = layout.chipHeight / 2 - tipsHeight - (lifted ? 7 : 0)
        let center = CGPoint(x: layout.pivot.x + distance * sin(angle), y: layout.pivot.y + distance * cos(angle))
        return PaletteChipView(label: label, colors: colors)
            .frame(width: layout.chipWidth, height: layout.chipHeight)
            .opacity(isAhead(index) ? 0.5 : 0.85)
            .scaleEffect(lifted ? 1.08 : 1)
            .rotationEffect(.radians(-angle))
            .position(center)
    }

    private func sampleColors(_ index: Int) -> [UInt32] {
        guard page == nil, !sample.isEmpty else { return [] }
        return (0..<3).map { sample[(index + $0 * 4) % sample.count] }
    }

    private func painted(_ index: Int) -> SpellPalette.PaintedMonth? {
        guard let page, page.months.indices.contains(index), case .painted(let month) = page.months[index] else { return nil }
        return month
    }

    private func isAhead(_ index: Int) -> Bool {
        guard let page, page.months.indices.contains(index), case .ahead = page.months[index] else { return page == nil }
        return true
    }

    /// Where the chips go for a given size: the longest fan that still fits inside it.
    struct Layout {
        let size: CGSize
        private let step = 6.5 * Double.pi / 180
        private let margin: CGFloat = 8

        var chipWidth: CGFloat { min(32, max(22, size.width * 0.12)) }
        var pivot: CGPoint { CGPoint(x: size.width / 2, y: margin) }
        func angle(for index: Int) -> Double { (Double(index) - 5.5) * step }

        /// Distance from the pivot to the chip's tip: what fits the height, and what keeps the end chips inside the width.
        private var tipDistance: CGFloat {
            let byHeight = size.height - margin - 2
            let byWidth = (size.width / 2 - chipWidth / 2 - 2) / CGFloat(sin(5.5 * step))
            return max(24, min(byHeight, byWidth))
        }

        var chipHeight: CGFloat { tipDistance + margin }
    }
}

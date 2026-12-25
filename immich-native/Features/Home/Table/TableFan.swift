import SwiftUI

/// Palette as a color fan: this year's twelve months, each chip painted with its month's three colors.
/// Closed while asleep, fanned open when awake. Drawn on a 250 × 150 sheet.
struct TableFan: View {
    let palette: SpellPalette?
    let size: CGSize
    let wake: TableWake

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let paper = Color(hex: 0xF7F3EA)
    /// The rivet the chips turn on.
    private static let pivot = CGPoint(x: 125, y: 128)

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.55 : 0.45).onSheet(60, 112, 130, 40)
            ForEach(0..<12, id: \.self) { month in
                chip(month)
                    .rotationEffect(
                        .degrees(TableArt.fanAngle(month: month, open: wake.isOpen)),
                        anchor: UnitPoint(x: 0.5, y: Self.pivot.y / 142)
                    )
                    .offset(x: Self.pivot.x - 16)
                    .animation(reduceMotion ? nil : wake.motion, value: wake.isOpen)
            }
            Circle().fill(Color(hex: 0xC99A4E))
                .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5) }
                .onSheet(Self.pivot.x - 6, Self.pivot.y - 6, 12, 12)
        }
        .tableSheet(250, 150, in: size)
    }

    /// Three bands of color over a paper end. A month without photos, or still ahead, is plain paper.
    private func chip(_ month: Int) -> some View {
        let painted: [UInt32]
        var ahead = false
        switch palette?.months[safe: month] {
        case .painted(let painting): painted = painting.standout.colors
        case .ahead: painted = []; ahead = true
        default: painted = []
        }
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(painted.enumerated()), id: \.offset) { _, rgb in Color(hex: rgb) }
                if painted.isEmpty { Color(hex: ahead ? 0xB9B2A4 : 0xDDD5C5) }
            }
            .frame(height: 94)
            Self.paper
        }
        .frame(width: 32, height: 142)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .background {
            RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.28)).offset(x: -1.5, y: 1.5)
        }
    }
}

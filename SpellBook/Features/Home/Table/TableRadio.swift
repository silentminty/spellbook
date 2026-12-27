import SwiftUI

/// Echoes as a radio with a lit dial over the library's years. Awake, the needle tunes to the year of the sound
/// its Bento tile is on. It makes no sound and leaves the station where it is. Drawn on a 230 × 142 sheet.
struct TableRadio: View {
    /// The oldest and the newest year in the library.
    let years: ClosedRange<Int>?
    let station: EchoesTuning.Station?
    let size: CGSize
    let wake: TableWake

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let wood = Color(hex: 0x7A3E16)
    private static let cream = Color(hex: 0xF2EADB)
    private static let red = Color(hex: 0xA6402F)

    private var needle: CGFloat {
        guard wake.isOpen, let station, let years else { return TableArt.dialRest }
        return TableArt.dialX(year: station.clip.recording.year, in: years)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            cabinet
            dial
            Rectangle().fill(Color(hex: 0xE0301E))
                .onSheet(-1.5, 25, 3, 36)
                .offset(x: needle)
                .animation(reduceMotion ? nil : .easeInOut(duration: wake.isOpen ? 0.65 : 0.35), value: needle)
            speaker
            knobs
        }
        .tableSheet(230, 142, in: size)
    }

    private var cabinet: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 30).fill(Self.red)
                .background { TableShadow(drop: wake.isOpen ? 16 : 8) }
                .onSheet(3, 3, 224, 136)
            RoundedRectangle(cornerRadius: 30).fill(Color(hex: 0xD25A42)).onSheet(3, 3, 224, 128)
            Capsule().fill(.white.opacity(0.45)).onSheet(28.5, 4.5, 173, 3)
        }
    }

    private var dial: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x3A1C12)).onSheet(18, 20, 194, 46)
            RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0xFFD48A)).onSheet(22, 24, 186, 38)
            Path { path in
                for tick in 0...16 {
                    let x = 34 + CGFloat(tick) * 10
                    path.move(to: CGPoint(x: x, y: 30))
                    path.addLine(to: CGPoint(x: x, y: tick % 4 == 0 ? 42 : 37))
                }
            }
            .stroke(Self.wood, lineWidth: 1.5)
            if let years {
                ForEach(TableArt.dialYears(years), id: \.self) { year in
                    Text(verbatim: String(year))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Self.wood)
                        .fixedSize()
                        .onSheet(TableArt.dialX(year: year, in: years) - 18, 46, 36, 13)
                }
            }
        }
    }

    private var speaker: some View {
        Path { path in
            for line in 0..<5 {
                let y = 80 + CGFloat(line) * 10
                path.move(to: CGPoint(x: 84, y: y))
                path.addLine(to: CGPoint(x: 168, y: y))
            }
        }
        .stroke(Color(hex: 0x7E2C20), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [1, 9]))
    }

    private var knobs: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(Self.cream).onSheet(24, 76, 48, 48)
            Circle().fill(Color(hex: 0xFFF9EC)).onSheet(31, 83, 34, 34)
            Circle().fill(Self.cream).onSheet(177, 84, 32, 32)
            Path { path in
                path.move(to: CGPoint(x: 48, y: 100))
                path.addLine(to: CGPoint(x: 58, y: 88))
                path.move(to: CGPoint(x: 193, y: 100))
                path.addLine(to: CGPoint(x: 193, y: 90))
            }
            .stroke(Self.red, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
    }
}

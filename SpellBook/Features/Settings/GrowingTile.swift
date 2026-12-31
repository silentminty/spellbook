import SwiftUI

/// A photo that grows from a tile to a page and back, again and again, to show what the switch under it does.
struct GrowingTile: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false
    @State private var image: UIImage?

    var body: some View {
        let still = !isOn || reduceMotion
        RestingTimeline(minimumInterval: 1.0 / 60, paused: still || !onScreen || scenePhase != .active) { time in
            let grown = still ? 0 : Self.grown(at: time)
            GeometryReader { proxy in
                let size = proxy.size
                let width = size.width * (0.36 + 0.64 * grown)
                let height = size.height * (0.44 + 0.56 * grown)
                Group {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 18 * (1 - grown)))
                // The tile starts 32% from the left and 28% from the top.
                .offset(x: size.width * 0.32 * (1 - grown), y: size.height * 0.28 * (1 - grown))
            }
        }
        .frame(height: 250)
        .background(Color(hex: 0x0A0720))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .accessibilityHidden(true)
        .task { if image == nil { image = await Self.photo() } }
    }

    /// 0 as a tile, 1 as a page, in a round of 3.6 s.
    private static func grown(at time: TimeInterval) -> CGFloat {
        let round = (time / 3.6).truncatingRemainder(dividingBy: 1)
        let ease = UnitCurve.bezier(
            startControlPoint: UnitPoint(x: 0.3, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
        return switch round {
        case ..<0.18: 0
        case ..<0.38: ease.value(at: (round - 0.18) / 0.2)
        case ..<0.72: 1
        case ..<0.92: 1 - ease.value(at: (round - 0.72) / 0.2)
        default: 0
        }
    }

    @concurrent private static func photo() async -> UIImage? {
        guard let url = SampleLibrary.photoFile("sunset-at-smoky-mountain"), let data = try? Data(contentsOf: url)
        else { return nil }
        return await ImagePipeline.decode(data, maxPixel: 1200)
    }
}

import SwiftUI

/// Positions in the 390 × 844 design, measured from the top edge of the screen.
struct ConnectBook: View {
    let page: ConnectModel.Page
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tucked: Bool { page == .server || page == .key }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: 0xFFB450).opacity(0.2), .clear],
                center: .center, startRadius: 0, endRadius: 165
            )
            .frame(width: 330, height: 330)
            Image("ConnectBook").resizable().frame(width: 390, height: 390)
                .scaleEffect(tucked ? 0.56 : 1)

            BookPhoto(
                id: "sunset-at-smoky-mountain", width: 92, height: 116, angle: -9, period: 4.3,
                position: CGPoint(x: 98, y: 234), travel: CGSize(width: 8, height: 54), page: page)
            BookPhoto(
                id: "chicago-from-highrise", width: 100, height: 126, angle: 3, period: 5.1,
                position: CGPoint(x: 200, y: 167), travel: CGSize(width: 0, height: 40), page: page)
            BookPhoto(
                id: "rose", width: 80, height: 100, angle: 9, period: 3.8,
                position: CGPoint(x: 294, y: 182), travel: CGSize(width: 4, height: 60), page: page)
        }
        .frame(width: 390, height: 390)
        .offset(y: tucked ? -150 : page == .opened ? 110 : 0)
        .scaleEffect(scale)
        .id(reduceMotion ? page : nil)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct BookPhoto: View {
    let id: String
    let width: CGFloat
    let height: CGFloat
    let angle: Double
    let period: Double
    let position: CGPoint
    let travel: CGSize
    let page: ConnectModel.Page
    @State private var photo: UIImage?

    var body: some View {
        let tucked = page == .server || page == .key
        let opened = page == .opened
        let shape = RoundedRectangle(cornerRadius: 14)
        let gold = Color(hex: 0xFFE2A0)
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Color.clear
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(gold.opacity(0.55), lineWidth: 1))
        .shadow(color: gold.opacity(0.32), radius: 12)
        .rotationEffect(.degrees(angle))
        .bob(amplitude: 4, period: period)
        .scaleEffect(tucked ? 0.1 : opened ? 1.55 : 1)
        .opacity(tucked ? 0 : 1)
        .offset(
            x: tucked ? 0 : position.x - 195 + (opened ? travel.width : 0),
            y: tucked ? 0 : position.y - 365 + (opened ? travel.height - 110 : 0)
        )
        .task {
            photo = await Self.thumbnail(id)
        }
    }

    @concurrent private static func thumbnail(_ id: String) async -> UIImage? {
        guard let url = SampleLibrary.photoFile(id), let data = try? Data(contentsOf: url) else { return nil }
        return await ImagePipeline.decode(data, maxPixel: 640)
    }
}

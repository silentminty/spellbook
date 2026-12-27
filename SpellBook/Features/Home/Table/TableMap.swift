import SwiftUI

/// Trips as a folded map with the last trip's route. Awake, up to three of its photos stand up. Without a trip
/// the map is blank. Drawn on a 300 × 190 sheet.
struct TableMap: View {
    /// The trip the Bento tile shows, and its pop-up map. Nil before the first trip.
    let story: TripStory.Saved?
    let scene: TripScene?
    let size: CGSize
    let wake: TableWake

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var route: [CGPoint] = []

    /// Where the route lies on the paper.
    private nonisolated static let routeRect = CGRect(x: 30, y: 72, width: 240, height: 80)
    private static let red = Color(hex: 0xD2503C)

    /// A card standing on the map, and its photo inside it.
    private static let cards: [(card: CGRect, photo: CGRect)] = [
        (CGRect(x: 50, y: 28, width: 54, height: 66), CGRect(x: 54, y: 32, width: 46, height: 54)),
        (CGRect(x: 122, y: 26, width: 60, height: 78), CGRect(x: 126, y: 30, width: 52, height: 66)),
        (CGRect(x: 202, y: 30, width: 50, height: 60), CGRect(x: 206, y: 34, width: 42, height: 48)),
    ]

    /// The covers of the days that stand on the Bento tile's map, in the order of the trip.
    private var photos: [Asset] {
        (scene?.busiest(Self.cards.count) ?? []).sorted { $0.dayKey < $1.dayKey }.map(\.cover)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            paper
            line
            standing
        }
        .tableSheet(300, 190, in: size)
        .task(id: story?.route ?? []) {
            let places = story?.route ?? []
            let fitted = await Self.fit(places)
            if !Task.isCancelled { route = fitted }
        }
    }

    @concurrent nonisolated private static func fit(_ places: [GeoPoint]) async -> [CGPoint] {
        TableArt.route(places, in: routeRect)
    }

    /// Four folds, lit and shaded in turn, with water along the bottom.
    private var paper: some View {
        ZStack(alignment: .topLeading) {
            TableShadow(drop: wake.isOpen ? 14 : 8, opacity: 0.45).onSheet(14, 62, 272, 118)
            fold([(6, 60), (78, 44), (78, 176), (6, 188)], 0xE6DCC4)
            fold([(78, 44), (150, 60), (150, 192), (78, 176)], 0xF4ECD8)
            fold([(150, 60), (222, 44), (222, 176), (150, 192)], 0xE6DCC4)
            fold([(222, 44), (294, 60), (294, 188), (222, 176)], 0xF4ECD8)
            Path { path in
                path.move(to: CGPoint(x: 6, y: 122))
                path.addQuadCurve(to: CGPoint(x: 78, y: 122), control: CGPoint(x: 46, y: 98))
                path.addQuadCurve(to: CGPoint(x: 150, y: 116), control: CGPoint(x: 110, y: 146))
                path.addQuadCurve(to: CGPoint(x: 222, y: 120), control: CGPoint(x: 190, y: 86))
                path.addQuadCurve(to: CGPoint(x: 294, y: 102), control: CGPoint(x: 254, y: 154))
                for (x, y) in [(294, 188), (222, 176), (150, 192), (78, 176), (6, 188)] {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.closeSubpath()
            }
            .fill(Color(hex: 0x8FBFC4))
        }
    }

    private func fold(_ corners: [(Int, Int)], _ color: UInt32) -> some View {
        Path { path in
            path.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        .fill(Color(hex: color))
    }

    @ViewBuilder private var line: some View {
        if let first = route.first, let last = route.last {
            Path { $0.addLines(route) }
                .stroke(Self.red, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: [7, 6]))
            ForEach(Array([first, last].enumerated()), id: \.offset) { _, end in
                Circle().fill(Self.red).onSheet(end.x - 6, end.y - 6, 12, 12)
            }
        }
    }

    private var standing: some View {
        let unit = min(size.width / 300, size.height / 190)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(Self.cards, photos).enumerated()), id: \.element.1.id) { _, pair in
                let (frame, asset) = pair
                Rectangle().fill(Color(hex: 0xF7F3EA))
                    .onSheet(frame.card.minX, frame.card.minY, frame.card.width, frame.card.height)
                AssetImage(
                    id: asset.id, thumbhash: asset.thumbhash,
                    maxPixel: Int((frame.photo.height * unit * displayScale * 1.4).rounded(.up))
                )
                .onSheet(frame.photo.minX, frame.photo.minY, frame.photo.width, frame.photo.height)
            }
        }
        .frame(width: 300, height: 190, alignment: .topLeading)
        // They fold up from the paper.
        .scaleEffect(x: 1, y: wake.isOpen ? 1 : 0.001, anchor: UnitPoint(x: 0.5, y: 104.0 / 190))
        .opacity(wake.isOpen ? 1 : 0)
        .animation(reduceMotion ? nil : wake.motion, value: wake.isOpen)
    }
}

import SwiftUI

/// The pop-up map: a trip's piece of paper lying on a table, with its route drawn on it and a photo standing
/// where each day was. Drawn at `TripBoard.size` and scaled to `width`.
struct TripBoardView: View {
    let story: TripStory.Saved
    let board: TripBoard
    let width: CGFloat
    var degrees = 8.0
    /// Indexes of the days that stand on the board.
    let shown: [Int]
    /// The raised day; the others step back. Nil stands them all up the same.
    var selected: Int?
    var pinScale: CGFloat = 1
    var select: ((Int) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paper: Paper = .loading

    private enum Paper { case loading, plain, cut(UIImage) }

    var body: some View {
        let scale = width / TripBoard.size.width
        ZStack(alignment: .topLeading) {
            sheet
            ForEach(shown, id: \.self) { i in
                if let pinIndex = story.pinDays.firstIndex(of: i), let cover = story.days[i].cover {
                    pin(i, pinIndex: pinIndex, cover: cover)
                }
            }
        }
        .frame(width: TripBoard.size.width, height: TripBoard.size.height)
        .scaleEffect(scale)
        .frame(width: width, height: TripBoard.size.height * scale)
        .task(id: board.world) {
            paper = .plain
            guard !story.route.isEmpty && story.days.contains(where: { $0.cover != nil }) else { return }
            let image = await TripMapArt.shared.paper(for: board)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { paper = image.map(Paper.cut) ?? .plain }
        }
    }

    // MARK: Paper

    /// The paper's thickness is the same shape again, darker and lower.
    private var sheet: some View {
        ZStack {
            layer(tint: Color(hex: 0x0B2228).opacity(0.7)).offset(y: 15)
            layer(tint: Color(hex: 0x8A7A5C)).offset(y: 9)
            layer(tint: Color(hex: 0xB8A684)).offset(y: 5)
            layer(tint: nil)
        }
        .accessibilityHidden(true)
    }

    private func layer(tint: Color?) -> some View {
        ZStack {
            switch paper {
            case .loading, .plain: SheetShape().fill(tint ?? Color(hex: 0xECE0C6))
            case .cut(let image):
                if let tint {
                    Image(uiImage: image).renderingMode(.template).resizable().foregroundStyle(tint)
                } else {
                    Image(uiImage: image).resizable()
                }
            }
            if tint == nil, board.route.count > 1 {
                RouteShape(points: board.route)
                    .stroke(Color(hex: 0xC2552B), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 6]))
            }
        }
        .frame(width: TripBoard.size.width, height: TripBoard.size.height)
        .rotationEffect(.degrees(degrees))
        .scaleEffect(x: 1, y: TripBoard.squash)
    }

    // MARK: Photos

    private static let photo = CGSize(width: 78, height: 84)
    private static let stick: CGFloat = 14

    @ViewBuilder private func pin(_ i: Int, pinIndex: Int, cover: Asset) -> some View {
        let day = story.days[i]
        let point = TripBoard.project(board.pins[pinIndex], degrees: degrees)
        let raised = selected == i
        let size = selected == nil ? pinScale : (raised ? 1.5 : 0.66) * pinScale
        let height = Self.photo.height + Self.stick
        let standing = VStack(spacing: 0) {
            AssetImage(id: cover.id, thumbhash: cover.thumbhash)
                .frame(width: Self.photo.width - 8, height: Self.photo.height - 8)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(4)
                .background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .brightness(selected == nil || raised ? 0 : -0.12)
                .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
            Rectangle().fill(Color(hex: 0x7A4A32)).frame(width: 4, height: Self.stick)
        }
        .scaleEffect(size, anchor: .bottom)
        // A small photo keeps a full-size touch target.
        .frame(width: max(Tokens.tapTarget, Self.photo.width * size), height: max(Tokens.tapTarget, height * size), alignment: .bottom)
        .contentShape(Rectangle())

        Group {
            if let select {
                Button { select(i) } label: { standing }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.accessibilityLabel)
                    .accessibilityAddTraits(raised ? .isSelected : [])
            } else {
                standing
            }
        }
        .alignmentGuide(.leading) { $0.width / 2 - point.x }
        .alignmentGuide(.top) { $0.height - point.y }
        // Nearer photos stand in front, and the raised one in front of all.
        .zIndex(raised ? 10_000 : point.y)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: selected)
    }
}

extension TripStory.Saved.Day {
    var accessibilityLabel: String {
        ["Day \(number)", place, LocalClock.string(date, .weekdayDayMonth), SpellSubtitle.photoCount(assets.count)]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// A sheet of paper without a map, with a dashed frame standing where the first photo will be.
struct BlankTripSheet: View {
    let width: CGFloat

    private static let degrees = 8.0
    private static let route = [CGPoint(x: 80, y: 190), CGPoint(x: 150, y: 114), CGPoint(x: 230, y: 165), CGPoint(x: 300, y: 102)]

    var body: some View {
        let scale = width / TripBoard.size.width
        let end = TripBoard.project(Self.route[3], degrees: Self.degrees)
        ZStack(alignment: .topLeading) {
            ZStack {
                sheet(Color(hex: 0x0B2228).opacity(0.7)).offset(y: 15)
                sheet(Color(hex: 0x8A7A5C)).offset(y: 9)
                sheet(Color(hex: 0xB8A684)).offset(y: 5)
                sheet(Color(hex: 0xECE0C6), route: true)
            }
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(hex: 0x0B2830).opacity(0.55))
                    .strokeBorder(.white, style: StrokeStyle(lineWidth: 3, dash: [7, 5]))
                    .overlay { Image(systemName: "plus").font(.system(size: 30, weight: .bold)).foregroundStyle(.white) }
                    .frame(width: 78, height: 84)
                Rectangle().fill(Color(hex: 0x7A4A32)).frame(width: 4, height: 14)
            }
            .alignmentGuide(.leading) { $0.width / 2 - end.x }
            .alignmentGuide(.top) { $0.height - end.y }
        }
        .frame(width: TripBoard.size.width, height: TripBoard.size.height, alignment: .topLeading)
        .scaleEffect(scale)
        .frame(width: width, height: TripBoard.size.height * scale)
        .accessibilityHidden(true)
    }

    private func sheet(_ color: Color, route: Bool = false) -> some View {
        SheetShape().fill(color)
            .overlay {
                if route {
                    RouteShape(points: Self.route)
                        .stroke(Color(hex: 0xC2552B), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 6]))
                }
            }
            .frame(width: TripBoard.size.width, height: TripBoard.size.height)
            .rotationEffect(.degrees(Self.degrees))
            .scaleEffect(x: 1, y: TripBoard.squash)
    }
}

/// The rounded sheet the paper is cut from (the same shape as `TripCutout`'s).
nonisolated private struct SheetShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            for step in 0..<120 {
                let a = Double(step) / 120 * 2 * .pi
                let x = pow(abs(cos(a)), 2.0 / 3) * (cos(a) < 0 ? -1 : 1), y = pow(abs(sin(a)), 2.0 / 3) * (sin(a) < 0 ? -1 : 1)
                let point = CGPoint(x: rect.midX + x * rect.width * 0.485, y: rect.midY + y * rect.height * 0.485)
                if step == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        }
    }
}

/// A line that rounds the corners between its points.
nonisolated private struct RouteShape: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { p in
            guard let first = points.first, let last = points.last else { return }
            p.move(to: first)
            for (a, b) in zip(points.dropFirst(), points.dropFirst(2)) {
                p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            p.addLine(to: last)
        }
    }
}

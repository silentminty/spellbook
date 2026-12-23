import SwiftUI

/// The pop-up map: a trip's paper lying on a table, with its route drawn on it and photos standing where they were
/// taken. Drawn at `TripBoard.size` and scaled to `width`.
struct TripBoardView: View {
    let scene: TripScene
    let width: CGFloat
    var degrees = 8.0
    /// The photos that stand on the map; nil stands them all.
    var shown: [TripScene.Stand]?
    /// The raised photo's id; the others step back. Nil stands them all up the same.
    var selected: String?
    var pinScale: CGFloat = 1
    var select: ((TripScene.Stand) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = width / TripBoard.size.width
        ZStack(alignment: .topLeading) {
            ForEach(Array(scene.sheets.enumerated()), id: \.offset) { _, sheet in
                TripSheetView(board: sheet.board, degrees: degrees)
                    .scaleEffect(sheet.scale)
                    .position(TripBoard.project(sheet.center, degrees: degrees))
            }
            ForEach(Array(scene.flights.enumerated()), id: \.offset) { _, flight in
                FlightShape(from: TripBoard.project(flight.from, degrees: degrees), to: TripBoard.project(flight.to, degrees: degrees))
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.5, 7]))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .accessibilityHidden(true)
            }
            ForEach(shown ?? scene.stands) { pin($0) }
        }
        .frame(width: TripBoard.size.width, height: TripBoard.size.height)
        .scaleEffect(scale)
        .frame(width: width, height: TripBoard.size.height * scale)
    }

    private static let photo = CGSize(width: 78, height: 84)
    private static let stick: CGFloat = 14

    private func pin(_ stand: TripScene.Stand) -> some View {
        let point = TripBoard.project(stand.point, degrees: degrees)
        let raised = selected == stand.id
        let size = selected == nil ? pinScale : (raised ? 1.5 : 0.66) * pinScale
        let height = Self.photo.height + Self.stick
        let standing = VStack(spacing: 0) {
            AssetImage(id: stand.cover.id, thumbhash: stand.cover.thumbhash)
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

        return Group {
            if let select {
                Button { select(stand) } label: { standing }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stand.label)
                    .accessibilityAddTraits(raised ? .isSelected : [])
            } else {
                standing
            }
        }
        .alignmentGuide(.leading) { $0.width / 2 - point.x }
        .alignmentGuide(.top) { $0.height - point.y }
        // Nearer photos stand in front, and the raised one in front of all.
        .zIndex(raised ? 10_000 : 1000 + point.y)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: selected)
    }
}

/// One sheet of paper with its map and route.
private struct TripSheetView: View {
    let board: TripBoard
    let degrees: Double
    @State private var paper: UIImage?

    init(board: TripBoard, degrees: Double) {
        self.board = board
        self.degrees = degrees
        // A map that was made before is there from the first frame.
        _paper = State(initialValue: TripMapArt.shared.ready(for: board))
    }

    /// The paper's thickness is the same shape again, darker and lower.
    var body: some View {
        ZStack {
            layer(tint: Color(hex: 0x0B2228).opacity(0.7)).offset(y: 15)
            layer(tint: Color(hex: 0x8A7A5C)).offset(y: 9)
            layer(tint: Color(hex: 0xB8A684)).offset(y: 5)
            layer(tint: nil)
        }
        .accessibilityHidden(true)
        .task(id: board.world) {
            paper = TripMapArt.shared.ready(for: board)
            guard paper == nil, !board.isBlank else { return }
            let image = await TripMapArt.shared.paper(for: board)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { paper = image }
        }
    }

    private func layer(tint: Color?) -> some View {
        ZStack {
            if let paper {
                if let tint {
                    Image(uiImage: paper).renderingMode(.template).resizable().foregroundStyle(tint)
                } else {
                    Image(uiImage: paper).resizable()
                }
            } else {
                SheetShape().fill(tint ?? Color(hex: 0xECE0C6))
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
}

/// A flight between two sheets: an arc above the table.
nonisolated private struct FlightShape: Shape {
    let from, to: CGPoint

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: from)
            let lift = max(36, hypot(to.x - from.x, to.y - from.y) * 0.35)
            p.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2, y: min(from.y, to.y) - lift))
        }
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

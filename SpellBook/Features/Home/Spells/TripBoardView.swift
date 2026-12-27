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
    /// The day whose way stands out; nil shows the whole route the same.
    var day: Int?
    /// Draws the route stop by stop.
    var drawing = false
    var select: ((TripScene.Stand) -> Void)?
    /// How much of a photo shows, while the map travels between a map with more photos and one with fewer.
    var opacity: ((TripScene.Stand) -> Double)?
    /// Marks where one photo stands, for its flight from and to the Home tile.
    var landing: (id: String, anchor: PhotoFlightAnchor, isAway: Bool)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = width / TripBoard.size.width
        ZStack(alignment: .topLeading) {
            ForEach(Array(scene.sheets.enumerated()), id: \.offset) { _, sheet in
                TripSheetView(board: sheet.board, degrees: degrees, day: day, drawing: drawing)
                    .scaleEffect(sheet.scale)
                    .position(TripBoard.project(sheet.center, degrees: degrees))
            }
            // On a small tile the names would be too small to read.
            if width > 280 {
                ForEach(Array(scene.sheets.enumerated()), id: \.offset) { _, sheet in
                    if let name = sheet.name {
                        let p = TripBoard.project(sheet.center, degrees: degrees)
                        Text(name).font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                            .fixedSize()
                            .position(x: p.x, y: p.y + TripBoard.size.height / 2 * sheet.scale * TripBoard.squash + 18)
                            .accessibilityHidden(true)
                    }
                }
            }
            ForEach(Array(scene.flights.enumerated()), id: \.offset) { _, flight in
                FlightShape(
                    from: TripBoard.project(flight.from, degrees: degrees),
                    to: TripBoard.project(flight.to, degrees: degrees)
                )
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.5, 7]))
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .offset(y: -TripSheetView.lift / 2)
                .accessibilityHidden(true)
            }
            ForEach(shown ?? scene.stands) { stand in pin(stand).opacity(opacity?(stand) ?? 1) }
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
        // Standing on the land, which lies above the table.
        let lift = TripSheetView.lift * (scene.sheets.first { $0.covers(stand.point) }?.scale ?? 1)
        let size = selected == nil ? pinScale : (raised ? 1.5 : 0.66) * pinScale
        let height = Self.photo.height + Self.stick
        let standing = VStack(spacing: 0) {
            AssetImage(id: stand.cover.id, thumbhash: stand.cover.thumbhash)
                .frame(width: Self.photo.width - 8, height: Self.photo.height - 8)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .opacity(landing?.id == stand.id && landing?.isAway == true ? 0 : 1)
                .background { if let landing, landing.id == stand.id { PhotoFlightAnchorView(anchor: landing.anchor) } }
                .padding(4)
                .background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .brightness(selected == nil || raised ? 0 : -0.12)
                .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
            Rectangle().fill(Color(hex: 0x7A4A32)).frame(width: 4, height: Self.stick)
        }
        .scaleEffect(size, anchor: .bottom)
        // A small photo keeps a full-size touch target.
        .frame(
            width: max(Tokens.tapTarget, Self.photo.width * size), height: max(Tokens.tapTarget, height * size),
            alignment: .bottom
        )
        .contentShape(Rectangle())

        return Group {
            if let select {
                Button {
                    select(stand)
                } label: {
                    standing
                }
                .buttonStyle(.plain)
                .accessibilityLabel(stand.label)
                .accessibilityAddTraits(raised ? .isSelected : [])
            } else {
                standing
            }
        }
        .alignmentGuide(.leading) { $0.width / 2 - point.x }
        .alignmentGuide(.top) { $0.height - point.y + lift }
        // Nearer photos stand in front, and the raised one in front of all.
        .zIndex(raised ? 10_000 : 1000 + point.y)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: selected)
    }
}

/// One sheet of paper with its map and route: the sea lies on the table and the land on the sea.
private struct TripSheetView: View {
    let board: TripBoard
    let degrees: Double
    let day: Int?
    let drawing: Bool
    /// The map on the table, and the part of the world it shows.
    @State private var laid: (world: TripBoard.WorldRect, paper: TripPaper)?
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    /// How far the land and everything on it stands above the sea.
    static let lift: CGFloat = 7

    private struct Request: Equatable {
        let world: TripBoard.WorldRect
        let online, active: Bool
    }

    init(board: TripBoard, degrees: Double, day: Int?, drawing: Bool) {
        self.board = board
        self.degrees = degrees
        self.day = day
        self.drawing = drawing
        // A map that was made before is there from the first frame.
        _laid = State(initialValue: TripMapArt.shared.ready(for: board).map { (board.world, $0) })
    }

    /// Each paper's thickness is the same shape again, darker and lower.
    var body: some View {
        let slip = laid.flatMap { board.world.slip(from: $0.world) }
        ZStack {
            if let paper = laid?.paper, let slip {
                Group {
                    if let sea = paper.sea {
                        sheet(sea, tint: Color(hex: 0x0B2228).opacity(0.7), y: 15)
                        sheet(sea, tint: Color(hex: 0x5E7F86), y: 9)
                        sheet(sea, tint: Color(hex: 0x86A9AE), y: 5)
                        sheet(sea, y: 0)
                        if let land = paper.land {
                            sheet(land, tint: .black.opacity(0.28), y: 2)
                            sheet(land, tint: Color(hex: 0x8A7A5C), y: -1)
                            sheet(land, tint: Color(hex: 0xB8A684), y: -4)
                        }
                    } else if let land = paper.land {
                        sheet(land, tint: Color(hex: 0x0B2228).opacity(0.7), y: 15)
                        sheet(land, tint: Color(hex: 0x8A7A5C), y: 6)
                        sheet(land, tint: Color(hex: 0xB8A684), y: 0)
                    }
                    if let land = paper.land { sheet(land, y: -Self.lift) }
                    if let names = paper.names { sheet(names, y: -Self.lift) }
                }
                .transformEffect(flat(slip))
            } else {
                blank(Color(hex: 0x0B2228).opacity(0.7), y: 15)
                blank(Color(hex: 0x8A7A5C), y: 6)
                blank(Color(hex: 0xB8A684), y: 0)
                blank(Color(hex: 0xECE0C6), y: -Self.lift)
            }
            if board.route.count > 1 {
                // A new line for each day, so it starts from nothing when it is drawn.
                lying(TripRoute(board: board, day: day, drawing: drawing).id("\(day ?? 0)-\(drawing)"), y: -Self.lift)
            }
        }
        .accessibilityHidden(true)
        .task(id: Request(world: board.world, online: app.network.isOnline, active: scenePhase != .background)) {
            await load()
        }
    }

    /// Keeps asking while the sheet is on screen. Coming back online or to the app starts over at once.
    private func load() async {
        guard laid?.world != board.world, !board.isBlank else { return }
        if let ready = TripMapArt.shared.ready(for: board) {
            laid = (board.world, ready)
            return
        }
        guard scenePhase != .background else { return }
        var wait = 2.0
        while !Task.isCancelled {
            if let paper = await TripMapArt.shared.paper(for: board) {
                guard !Task.isCancelled else { return }
                withAnimation(Motion.fade) { laid = (board.world, paper) }
                return
            }
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            wait = min(60, wait * 2)
        }
    }

    /// Moves a map of nearly the same place to where it belongs on this board, once it is turned and laid flat.
    private func flat(_ slip: CGAffineTransform) -> CGAffineTransform {
        guard !slip.isIdentity else { return slip }
        let center = CGAffineTransform(translationX: -TripBoard.size.width / 2, y: -TripBoard.size.height / 2)
        let lay = center.concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(scaleX: 1, y: TripBoard.squash)).concatenating(center.inverted())
        return lay.inverted().concatenating(slip).concatenating(lay)
    }

    private func sheet(_ image: UIImage, tint: Color? = nil, y: CGFloat) -> some View {
        lying(
            Image(uiImage: image).renderingMode(tint == nil ? .original : .template).resizable().foregroundStyle(
                tint ?? .white), y: y)
    }

    private func blank(_ color: Color, y: CGFloat) -> some View { lying(SheetShape().fill(color), y: y) }

    private func lying(_ content: some View, y: CGFloat) -> some View {
        content
            .frame(width: TripBoard.size.width, height: TripBoard.size.height)
            .rotationEffect(.degrees(degrees))
            .scaleEffect(x: 1, y: TripBoard.squash)
            .offset(y: y)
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
    private static let route = [
        CGPoint(x: 80, y: 190), CGPoint(x: 150, y: 114), CGPoint(x: 230, y: 165), CGPoint(x: 300, y: 102),
    ]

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
                    .overlay {
                        Image(systemName: "plus").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                    }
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
                        .stroke(
                            Color(hex: 0xC2552B),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 6]))
                }
            }
            .frame(width: TripBoard.size.width, height: TripBoard.size.height)
            .rotationEffect(.degrees(Self.degrees))
            .scaleEffect(x: 1, y: TripBoard.squash)
    }
}

/// The rounded sheet the papers are cut from (the same shape as `TripCutout`'s).
nonisolated private struct SheetShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            for step in 0..<120 {
                let a = Double(step) / 120 * 2 * .pi
                let x = pow(abs(cos(a)), 2.0 / 3) * (cos(a) < 0 ? -1 : 1),
                    y = pow(abs(sin(a)), 2.0 / 3) * (sin(a) < 0 ? -1 : 1)
                let point = CGPoint(x: rect.midX + x * rect.width * 0.485, y: rect.midY + y * rect.height * 0.485)
                if step == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        }
    }
}

/// A line through all of its points, softly bent where the way goes on and sharp where it turns back.
nonisolated private struct RouteShape: Shape {
    let points: [CGPoint]
    /// Which legs to draw, each named by the point it goes to; nil draws them all.
    var legs: [Int]?
    /// How many legs are drawn so far. Each takes the same time and slows down at its stop.
    var progress: CGFloat = .infinity

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            let legs = legs ?? Array(points.indices.dropFirst())
            for (n, end) in legs.enumerated() where CGFloat(n) < progress && points.indices.contains(end) && end > 0 {
                let part = min(1, progress - CGFloat(n))
                let whole = Path {
                    $0.move(to: points[end - 1]); add(end, to: &$0)
                }
                if part >= 1 {
                    // One line from stop to stop keeps the dashes even.
                    if n == 0 || legs[n - 1] != end - 1 { p.move(to: points[end - 1]) }
                    add(end, to: &p)
                } else {
                    let eased = part * part * (3 - 2 * part)
                    if n == 0 || legs[n - 1] != end - 1 { p.move(to: points[end - 1]) }
                    let tip = whole.trimmedPath(from: 0, to: max(0.001, eased))
                    tip.forEach { element in
                        switch element {
                        case .line(let to): p.addLine(to: to)
                        case .quadCurve(let to, let c): p.addQuadCurve(to: to, control: c)
                        case .curve(let to, let a, let b): p.addCurve(to: to, control1: a, control2: b)
                        case .move, .closeSubpath: break
                        }
                    }
                }
            }
        }
    }

    private func add(_ end: Int, to path: inout Path) {
        let a = points[end - 1], b = points[end]
        let reach = hypot(b.x - a.x, b.y - a.y) / 3
        let from = heading(at: end - 1), to = heading(at: end)
        path.addCurve(
            to: b, control1: CGPoint(x: a.x + from.x * reach, y: a.y + from.y * reach),
            control2: CGPoint(x: b.x - to.x * reach, y: b.y - to.y * reach))
    }

    /// The direction the line has at a point: between the way in and the way out, and weaker the sharper the turn.
    private func heading(at i: Int) -> CGPoint {
        guard i > 0, i + 1 < points.count else { return .zero }
        func way(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let d = hypot(b.x - a.x, b.y - a.y)
            return d > 0 ? CGPoint(x: (b.x - a.x) / d, y: (b.y - a.y) / d) : .zero
        }
        let into = way(points[i - 1], points[i]), out = way(points[i], points[i + 1])
        return CGPoint(x: (into.x + out.x) / 2, y: (into.y + out.y) / 2)
    }
}

/// The route on a sheet. With a day, that day's way is bright and the rest faint; `drawing` draws it stop by stop.
private struct TripRoute: View {
    let board: TripBoard
    let day: Int?
    let drawing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    /// The time to draw it all, whatever the number of legs.
    static let duration = 2.2

    var body: some View {
        // The way to a stop belongs to the stop's day.
        let all = Array(board.route.indices.dropFirst())
        let bright = day.map { day in all.filter { board.routeDays[$0] == day } } ?? all
        let animates = drawing && !reduceMotion
        ZStack {
            if let day {
                // While playing, the days to come aren't there yet.
                line(all.filter { board.routeDays[$0] != day && (!drawing || board.routeDays[$0] < day) }).opacity(0.3)
            }
            line(bright, progress: animates && !drawn ? 0 : CGFloat(bright.count))
        }
        .task {
            guard animates else { return }
            // After the map has grown into place.
            do { try await Task.sleep(for: .seconds(0.35)) } catch { return }
            withAnimation(.linear(duration: Self.duration)) { drawn = true }
        }
    }

    private func line(_ legs: [Int], progress: CGFloat = .infinity) -> some View {
        RouteShape(points: board.route, legs: legs, progress: progress)
            .stroke(
                Color(hex: 0xC2552B), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 6]))
    }
}

import SwiftUI

/// Daydream as a pocket watch without a lid, in black steel: the day's photo in its face, inside a 24-hour ring of
/// sky colors with noon on top. Waking, a small sun rides the ring once from 5 AM to now while the day's earlier
/// photos pass in the face; then it keeps the time. Drawn on a 200 × 254 sheet.
///
/// Like the Bento tile, which isn't built while the table is, the watch has today's day made when it is in view.
struct TableWatch: View {
    /// The day's photo closest to now, the one the Bento tile shows. Nil until the day is made.
    let photo: Asset?
    /// The time `photo` was picked for.
    let now: Date
    let size: CGSize
    let wake: TableWake
    /// Home is on top, the app is active and nothing covers it.
    let onTop: Bool
    /// Asks for the photo and the time to be brought up to now.
    let tick: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stationaryTable) private var stationary
    @State private var inViewport = false
    private var visible: Bool { stationary || inViewport }
    /// The faces in the photo, so that the round crop keeps them in view as the Bento tile does.
    @State private var faces: (id: String, boxes: [CGRect])?
    /// Where the sun is on the ring.
    @State private var angle = TableArt.watchRest
    /// The earlier photos, only during the ride.
    @State private var passing: Passing?
    /// Counts sweeps, so that one that was cut short doesn't end the next.
    @State private var sweeps = 0

    private struct Passing {
        let photos: [Asset]
        /// Where the sun is when each of them makes way.
        let changes: [Double]
    }

    private var store: DaydreamStore { session.daydream }

    var body: some View {
        let unit = min(size.width / 200, size.height / 254)
        let minute = Self.minute(now)
        let pixels = Int((WatchFace.window * unit * displayScale).rounded(.up))
        let making = visible && onTop && store.isReady
        let day = DaydreamRules.dayStart(now)
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.7 : 0.6).onSheet(-2, 72, 204, 204)
            WatchCase()
            picture(minute: minute, pixels: pixels).onSheet(44, 104, WatchFace.window, WatchFace.window)
            if let passing {
                WatchPassing(photos: passing.photos, changes: passing.changes, angle: angle, pixels: pixels)
                    .onSheet(44, 104, WatchFace.window, WatchFace.window)
                    .transition(.opacity)
            }
            WatchGlass()
            WatchSun(angle: angle)
        }
        .tableSheet(200, 254, in: size)
        .onScrollVisibilityChange(threshold: 0.01) { inViewport = $0 }
        .task(id: visible && onTop) {
            if visible, onTop { session.library.catchUp() }
        }
        .task(id: making ? day : nil) {
            guard making else { return }
            tick()
            await store.ensureToday(now: Date())
        }
        .task(id: wake) { await followClock() }
        .onChange(of: wake.isOpen, initial: true) { wake.isOpen ? open() : close() }
        .onChange(of: minute) { if wake.isOpen, passing == nil { point(at: minute) } }
    }

    private static func minute(_ date: Date) -> Int {
        Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
    }

    // MARK: The sun

    private func open() {
        let date = Date()
        let end = TableArt.watchAngle(minute: Self.minute(date))
        guard wake.moves else {
            angle = end
            return
        }
        sweeps += 1
        let sweep = sweeps
        let photos = store.photos
        let shown = Array(photos.prefix((DaydreamRules.closestIndex(in: photos, at: date) ?? 0) + 1))
        angle = TableArt.watchRest
        withAnimation(.easeOut(duration: 0.25)) {
            passing = Passing(
                photos: Array(shown.dropLast()),
                changes: TableArt.watchChanges(minutes: shown.map { LocalClock.minuteOfDay($0.localDate) }))
        }
        withAnimation(
            .timingCurve(0.45, 0, 0.3, 1, duration: TableArt.watchSweep(to: end)), completionCriteria: .removed
        ) {
            angle = end
        } completion: {
            guard sweeps == sweep else { return }
            passing = nil
            // The minute may have changed on the way.
            if wake.isOpen { point(at: Self.minute(Date())) }
        }
    }

    private func close() {
        sweeps += 1
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            passing = nil
            angle = TableArt.watchRest
        }
    }

    private func point(at minute: Int) {
        let next = TableArt.watchAngle(minute: minute)
        guard next != angle else { return }
        // A new day starts over at 5 AM, without going all the way back.
        withAnimation(reduceMotion || next < angle ? nil : .easeOut(duration: 0.3)) { angle = next }
    }

    /// While the watch goes, sleeps until the next photo or minute.
    private func followClock() async {
        guard wake.isOpen else { return }
        tick()
        guard wake.moves else { return }
        while !Task.isCancelled {
            let now = Date()
            let minute = Calendar.current.dateInterval(of: .minute, for: now)?.end ?? now.addingTimeInterval(60)
            let change = DaydreamTile.nextUpdate(in: store.photos, after: now) ?? minute
            do { try await Task.sleep(for: .seconds(max(1, min(change, minute).timeIntervalSince(now)))) } catch {
                return
            }
            tick()
        }
    }

    // MARK: The photo in the face

    private func picture(minute: Int, pixels: Int) -> some View {
        ZStack {
            if let photo {
                let crop = TableWindow.crop(
                    ratio: photo.ratio, in: CGSize(width: WatchFace.window, height: WatchFace.window),
                    faces: faces?.id == photo.id ? faces?.boxes ?? [] : [])
                AssetImage(
                    id: photo.id, thumbhash: photo.thumbhash, size: .preview, maxPixel: pixels, progressive: true
                ) { image in
                    Task { await findFaces(in: image, of: photo.id) }
                }
                .frame(width: crop.width, height: crop.height)
                .position(x: crop.midX, y: crop.midY)
                .id(photo.id)
                .transition(.opacity)
            } else {
                let sky = DaydreamTrack.sky(minute: minute)
                LinearGradient(
                    colors: [Color(hex: sky.top), Color(hex: sky.bottom)], startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(width: WatchFace.window, height: WatchFace.window)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: photo?.id)
        .clipShape(Circle())
    }

    /// Once per photo, when its picture is there.
    private func findFaces(in image: UIImage, of id: String) async {
        guard faces?.id != id else { return }
        let known = await DaydreamFaces(store: session.people, people: store.pick.ids).known(in: id)
        let boxes = await DaydreamFaces.choose(known, in: image)
        // The next photo may have taken its place meanwhile.
        guard photo?.id == id else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { faces = (id, boxes) }
    }
}

/// How a whole photo lies behind a small window on the table.
enum TableWindow {
    /// In the middle, or on its faces once they are known.
    static func crop(ratio: Double, in window: CGSize, faces: [CGRect]) -> CGRect {
        let ratio = ratio.isFinite && ratio > 0 ? ratio : 1
        let shape = window.width / window.height
        // The share of the photo's width and height that shows in the window.
        let focus = DaydreamFraming.focus(
            on: faces, visible: CGSize(width: min(1, shape / ratio), height: min(1, ratio / shape)))
        return SpinProjector.fillRect(
            image: CGSize(width: ratio, height: 1), in: CGRect(origin: .zero, size: window),
            focus: focus ?? CGPoint(x: 0.5, y: 0.5),
            anchor: CGPoint(x: 0.5, y: focus == nil ? 0.5 : 0.4))
    }
}

private enum WatchSteel {
    static let fill = LinearGradient(
        stops: [
            .init(color: Color(hex: 0x6A7080), location: 0), .init(color: Color(hex: 0x1F222B), location: 0.38),
            .init(color: Color(hex: 0x464B58), location: 0.6), .init(color: Color(hex: 0x14161C), location: 1),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Bright enough to find the watch while it sleeps in the half dark.
    static let edge = Color(hex: 0xB4BAC8)
    static let dark = Color(hex: 0x101217)
}

/// Where things are on the watch's sheet.
private nonisolated enum WatchFace {
    static let center = CGPoint(x: 100, y: 160)
    /// The photo's width.
    static let window: CGFloat = 112
    /// The middle of the ring of sky colors, and how wide it is.
    static let ring: CGFloat = 69
    static let ringWidth: CGFloat = 13
}

/// The chain, the crown and the case, with the ring of sky colors.
private struct WatchCase: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            chain.stroke(Color(hex: 0x1B1D25), style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [1, 8]))
            chain.stroke(Color(hex: 0x7A8090), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 8]))
            Circle().stroke(Color(hex: 0x1B1D25), lineWidth: 8).onSheet(86, 16, 28, 28)
            Circle().stroke(Color(hex: 0x8A91A2), lineWidth: 3.5).onSheet(86, 16, 28, 28)
            RoundedRectangle(cornerRadius: 5).fill(WatchSteel.fill).onSheet(88, 44, 24, 16)
            Path { path in
                for x in [94, 100, 106] {
                    path.move(to: CGPoint(x: x, y: 46))
                    path.addLine(to: CGPoint(x: x, y: 58))
                }
            }
            .stroke(WatchSteel.dark, lineWidth: 1.5)
            RoundedRectangle(cornerRadius: 8).fill(WatchSteel.fill).onSheet(80, 58, 40, 22)
            Circle().fill(WatchSteel.fill).onSheet(12, 72, 176, 176)
            Circle().stroke(WatchSteel.edge.opacity(0.75), lineWidth: 1.5).onSheet(13, 73, 174, 174)
            Circle().fill(WatchSteel.dark).onSheet(22, 82, 156, 156)
            part(TableArt.watchDawn, 0xF2A488)
            part(TableArt.watchDay, 0x8EC5E8)
            part(TableArt.watchEvening, 0xEE8350)
            part(TableArt.watchNight, 0x2B3A7C)
        }
        .frame(width: 200, height: 254, alignment: .topLeading)
    }

    private func part(_ span: ClosedRange<Double>, _ color: UInt32) -> some View {
        Path {
            $0.addArc(
                center: WatchFace.center, radius: WatchFace.ring, startAngle: .degrees(span.lowerBound - 90),
                endAngle: .degrees(span.upperBound - 90), clockwise: false)
        }
        .stroke(Color(hex: color), lineWidth: WatchFace.ringWidth)
    }

    private var chain: Path {
        Path { path in
            path.move(to: CGPoint(x: 108, y: 24))
            path.addCurve(to: CGPoint(x: 196, y: 4), control1: CGPoint(x: 130, y: -6), control2: CGPoint(x: 168, y: 18))
            path.addCurve(
                to: CGPoint(x: 262, y: -6), control1: CGPoint(x: 224, y: -10), control2: CGPoint(x: 238, y: 12))
        }
    }
}

/// The photo's dark edge and the glint on the glass over it.
private struct WatchGlass: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle().stroke(WatchSteel.dark, lineWidth: 6).onSheet(43, 103, 114, 114)
            Path {
                $0.addArc(
                    center: WatchFace.center, radius: 49, startAngle: .degrees(205), endAngle: .degrees(248),
                    clockwise: false)
            }
            .stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        .frame(width: 200, height: 254, alignment: .topLeading)
    }
}

/// The small sun that rides on the ring, a moon after dark. The only part drawn again on the way.
private struct WatchSun: View, Animatable {
    var angle: Double

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        light
            // Carried around the ring, but always upright.
            .offset(
                x: WatchFace.center.x - 10.5 + WatchFace.ring * sin(angle * .pi / 180),
                y: WatchFace.center.y - 10.5 - WatchFace.ring * cos(angle * .pi / 180)
            )
            .frame(width: 200, height: 254, alignment: .topLeading)
    }

    @ViewBuilder private var light: some View {
        if TableArt.watchHasMoon(angle: angle) {
            ZStack {
                Circle().fill(Color(hex: 0x18224F))
                Path { path in
                    path.addArc(
                        center: CGPoint(x: 10.5, y: 10.5), radius: 8, startAngle: .degrees(-60), endAngle: .degrees(60),
                        clockwise: true)
                    path.addQuadCurve(to: CGPoint(x: 14.5, y: 3.57), control: CGPoint(x: 7.5, y: 10.5))
                    path.closeSubpath()
                }
                .fill(Color(hex: 0xF4F2E6))
            }
            .frame(width: 21, height: 21)
        } else {
            ZStack {
                Circle().fill(Color(hex: 0xFFF3D0))
                Circle().inset(by: 3).fill(Color(hex: 0xFFC94D))
            }
            .frame(width: 21, height: 21)
        }
    }
}

/// The day's earlier photos, one over the other. Each fades out as the sun gets to where the next one begins, and
/// the last one uncovers the photo of now.
private struct WatchPassing: View, Animatable {
    let photos: [Asset]
    let changes: [Double]
    var angle: Double
    let pixels: Int

    /// Degrees the sun moves while one photo fades into the next.
    private static let fade = 5.0

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            ForEach(Array(zip(photos, changes).enumerated().reversed()), id: \.offset) { _, item in
                let (photo, change) = item
                let crop = TableWindow.crop(
                    ratio: photo.ratio, in: CGSize(width: WatchFace.window, height: WatchFace.window), faces: [])
                AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .thumbnail, maxPixel: pixels)
                    .frame(width: crop.width, height: crop.height)
                    .position(x: crop.midX, y: crop.midY)
                    .opacity(min(1, max(0, (change - angle) / Self.fade + 1)))
            }
        }
        .frame(width: WatchFace.window, height: WatchFace.window)
        .clipShape(Circle())
    }
}

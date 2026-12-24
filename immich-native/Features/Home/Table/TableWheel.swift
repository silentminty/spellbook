import SwiftUI

/// Daydream as a day wheel, half day and half night, with the day's photo in the middle. Awake, it turns to the
/// time now. Drawn on a 160 × 160 sheet.
///
/// Like the Bento tile, which isn't built while the table is, the wheel has today's day made when it is in view.
struct TableWheel: View {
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
    @State private var visible = false
    /// The faces in the photo, so that the round crop keeps them in view as the Bento tile does.
    @State private var faces: (id: String, boxes: [CGRect])?

    private var store: DaydreamStore { session.daydream }

    var body: some View {
        let unit = min(size.width / 160, size.height / 160)
        let minute = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        let making = visible && onTop && store.isReady
        let day = DaydreamRules.dayStart(now)
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.65 : 0.55).onSheet(2, 36, 156, 140)
            wheel
                .rotationEffect(.degrees(wake.isOpen ? TableArt.wheelAngle(minute: minute) : 0))
                .animation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.2), value: wake.isOpen)
            picture(minute: minute, pixels: Int((100 * unit * displayScale).rounded(.up)))
                .onSheet(36, 36, 88, 88)
            Circle().stroke(Color(hex: 0xF7F3EA), lineWidth: 5).onSheet(36, 36, 88, 88)
        }
        .tableSheet(160, 160, in: size)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .task(id: visible && onTop ? [session.timeline.revision, session.library.revision] : nil) {
            if visible, onTop, session.timeline.hasCompleteSnapshot { session.library.ensureLoaded() }
        }
        .task(id: making ? day : nil) {
            guard making else { return }
            tick()
            await store.ensureToday(now: Date())
        }
        .task(id: wake) { await followClock() }
    }

    /// While the wheel moves, sleeps until the next photo or minute.
    private func followClock() async {
        guard wake.isOpen else { return }
        tick()
        guard wake.moves else { return }
        while !Task.isCancelled {
            let now = Date()
            let minute = Calendar.current.dateInterval(of: .minute, for: now)?.end ?? now.addingTimeInterval(60)
            let change = DaydreamTile.nextUpdate(in: store.photos, after: now) ?? minute
            do { try await Task.sleep(for: .seconds(max(1, min(change, minute).timeIntervalSince(now)))) }
            catch { return }
            tick()
        }
    }

    @ViewBuilder private func picture(minute: Int, pixels: Int) -> some View {
        Group {
            if let photo {
                let crop = crop(photo)
                AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .preview, maxPixel: pixels, progressive: true) { image in
                    Task { await findFaces(in: image, of: photo.id) }
                }
                .frame(width: crop.width, height: crop.height)
                .position(x: crop.midX, y: crop.midY)
                .id(photo.id)
            } else {
                let sky = DaydreamTrack.sky(minute: minute)
                LinearGradient(colors: [Color(hex: sky.top), Color(hex: sky.bottom)], startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(width: 88, height: 88)
        .clipShape(Circle())
    }

    /// The whole photo's place behind the round window: in the middle, or on its faces once they are known.
    private func crop(_ photo: Asset) -> CGRect {
        let window = CGSize(width: 88, height: 88)
        let ratio = photo.ratio.isFinite && photo.ratio > 0 ? photo.ratio : 1
        let boxes = faces?.id == photo.id ? faces?.boxes ?? [] : []
        // The share of the photo's width and height that shows in a square window.
        let focus = DaydreamFraming.focus(on: boxes, visible: CGSize(width: min(1, 1 / ratio), height: min(1, ratio)))
        return SpinProjector.fillRect(image: CGSize(width: ratio, height: 1), in: CGRect(origin: .zero, size: window),
                                      focus: focus ?? CGPoint(x: 0.5, y: 0.5),
                                      anchor: CGPoint(x: 0.5, y: focus == nil ? 0.5 : 0.4))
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

    /// Day above with the sun, night below with the moon and stars.
    private var wheel: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(Color(hex: 0xF6C667)).onSheet(4, 4, 152, 152)
            Path { path in
                path.addArc(center: CGPoint(x: 80, y: 80), radius: 76,
                            startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                path.closeSubpath()
            }
            .fill(Color(hex: 0x26305E))
            sun
            moon
            ForEach(Array([(40.0, 120.0, 1.8), (28, 100, 1.5), (118, 122, 1.8), (134, 98, 1.5), (56, 136, 1.3)].enumerated()),
                    id: \.offset) { _, star in
                Circle().fill(.white).onSheet(star.0 - star.2, star.1 - star.2, star.2 * 2, star.2 * 2)
            }
        }
        .frame(width: 160, height: 160, alignment: .topLeading)
    }

    private var sun: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(Color(hex: 0xFFF6DC)).onSheet(70, 11, 20, 20)
            Path { path in
                for (x, y, dx, dy) in [(80, 4, 0, 5), (62, 9, 3, 4), (98, 9, -3, 4), (57, 24, 5, 0), (98, 24, 5, 0)] {
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x + dx, y: y + dy))
                }
            }
            .stroke(Color(hex: 0xFFF6DC), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }

    /// A crescent under the photo.
    private var moon: some View {
        Path { path in
            path.addArc(center: CGPoint(x: 82.88, y: 137.5), radius: 10,
                        startAngle: .degrees(71.8), endAngle: .degrees(288.2), clockwise: false)
            path.addArc(center: CGPoint(x: 86, y: 137.5), radius: 9.5,
                        startAngle: .degrees(270), endAngle: .degrees(90), clockwise: true)
            path.closeSubpath()
        }
        .fill(Color(hex: 0xF4F2E6))
    }
}

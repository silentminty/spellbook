import SwiftUI

extension EnvironmentValues {
    @Entry var homeScrolling = false
}

/// Tells Home when it scrolls, and lets its idle motion rest meanwhile. Search uses it too.
/// Only phase changes reach the deck. Scrolling never sends offsets through the tile.
struct HomeScrollActivity: ViewModifier {
    @State private var scrolling = false

    func body(content: Content) -> some View {
        content
            .environment(\.homeScrolling, scrolling)
            .motionRests(scrolling)
            .onScrollPhaseChange { _, phase in scrolling = phase != .idle }
    }
}

struct DaydreamCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scene
    @Environment(\.homeScrolling) private var scrolling
    @Environment(\.motionRests) private var rests
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var visible = false
    @State private var now = Date()
    @State private var selectionTime = Date()
    @State private var preparedDay: Date?
    @State private var picture: Picture?
    @State private var tile = SpellTile()

    private struct Picture {
        let photo: Asset
        let image: UIImage
        let faces: [CGRect]
    }

    private var store: DaydreamStore { session.daydream }
    private var onScreen: Bool {
        visible && scene == .active && router.section == .home
            && router.paths[.home, default: []].isEmpty && !router.showSearch && router.viewer == nil
    }

    var body: some View {
        let running = onScreen && !scrolling
        let ready = running && store.isReady
        // Making a day goes on while Home scrolls: it runs off the main thread, and starting over
        // after every scroll would ask the server for the same things again.
        let making = onScreen && store.isReady
        let day = DaydreamRules.dayStart(now)
        let photos = store.photos
        let photo = DaydreamRules.closestIndex(in: photos, at: selectionTime).map { photos[$0] }
        // While a replacement loads, the caption, tap and VoiceOver all belong to the visible picture.
        let shown = picture.flatMap { item in photos.contains { $0.id == item.photo.id } ? item : nil }
        let title = (shown?.photo ?? photo).map(DaydreamTile.Title.init)
        let minute = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        let name = SpellID.impossibleDay.title
        Button {
            router.daydreamTilePicture = shown.map { ($0.photo.id, .init(image: $0.image, faces: $0.faces)) }
            router.open(outOf: padHoleObject) {
                SpellCaster.openDaydream(minute: title?.minute, from: tile, router: router)
            }
        } label: {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let bounds = geometry.size
                    let _ = describeTile(shown, kicker: title?.kicker, minute: minute, box: bounds)
                    let colors = DaydreamTrack.sky(minute: minute)
                    LinearGradient(
                        colors: [Color(hex: colors.top), Color(hex: colors.bottom)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .overlay {
                        if let picture = shown {
                            let rect = Self.crop(picture, box: bounds)
                            Image(uiImage: picture.image).resizable()
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                                .id(picture.photo.id)
                                .transition(.opacity)
                        }
                    }
                    .overlay { SpellPhotoShade() }
                    .overlay { DaydreamArc(size: size, minute: minute) }
                    .overlay(alignment: .bottomLeading) { caption(title?.kicker) }
                    .clipped()
                    // At 5 AM the previous day's first photo would briefly be closest.
                    // Wait for the draw before requesting a preview.
                    .task(id: ready && preparedDay == day ? photo?.id : nil) {
                        guard ready, preparedDay == day, let photo, picture?.photo.id != photo.id,
                            let index = store.closestIndex(at: Date()), store.photos[index].id == photo.id
                        else { return }
                        await load(photo, pixels: Int((max(bounds.width, bounds.height) * scale).rounded(.up)))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .impossibleDay)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + (title.map { ": " + $0.spoken } ?? ""))
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .task(id: running) {
            if running { session.library.catchUp() }
        }
        .task(id: making ? day : nil) {
            guard making else { return }
            let start = Date()
            guard DaydreamRules.dayStart(start) == day else { return }
            await store.ensureToday(now: start)
            if !Task.isCancelled { preparedDay = day }
        }
        // At rest the clock stands still; the photo and its light stay.
        .task(id: running && !rests ? photos.map(\.id) : nil) {
            if running && !rests { await followClock(photos) }
        }
    }

    private static func crop(_ picture: Picture, box: CGSize) -> CGRect {
        let full = picture.image.size
        let fill = max(box.width / full.width, box.height / full.height)
        let focus = DaydreamFraming.focus(
            on: picture.faces,
            visible: CGSize(width: box.width / (full.width * fill), height: box.height / (full.height * fill)))
        return SpinProjector.fillRect(
            image: full, in: CGRect(origin: .zero, size: box),
            focus: focus ?? CGPoint(x: 0.5, y: 0.5), anchor: CGPoint(x: 0.5, y: 0.4))
    }

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile(_ picture: Picture?, kicker: String?, minute: Int, box: CGSize) {
        tile.anchor.cornerRadius = size.radius
        tile.anchor.pose = picture.map {
            PhotoFlightPose(assetID: $0.photo.id, image: $0.image, frame: Self.crop($0, box: box))
        }
        tile.cover = AnyView(
            SpellPhotoShade()
                .overlay { DaydreamArc(size: size, minute: minute) }
                .overlay(alignment: .bottomLeading) { caption(kicker) })
    }

    /// Sleep until the next photo or reset, waking only on minute boundaries to move the light.
    private func followClock(_ photos: [Asset]) async {
        now = Date()
        while !Task.isCancelled {
            selectionTime = now
            guard let change = DaydreamTile.nextUpdate(in: photos, after: now) else { return }
            repeat {
                let minute = Calendar.current.dateInterval(of: .minute, for: now)?.end ?? now.addingTimeInterval(60)
                do { try await Task.sleep(for: .seconds(min(change, minute).timeIntervalSinceNow)) } catch { return }
                now = Date()
            } while now < change
        }
    }

    private func load(_ photo: Asset, pixels: Int) async {
        guard pixels > 0, !Task.isCancelled else { return }
        let faces = DaydreamFaces(store: session.people, people: store.pick.ids)
        async let known = faces.known(in: photo.id)
        guard let image = try? await session.pipeline.image(photo.id, .preview, maxPixel: pixels) else {
            if !Task.isCancelled { picture = nil }
            return
        }
        guard !Task.isCancelled else { return }
        let boxes = await DaydreamFaces.choose(known, in: image)
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            picture = Picture(photo: photo, image: image, faces: boxes)
        }
    }

    private func caption(_ line: String?) -> some View {
        let font: Font =
            switch size {
            case .large: .title3
            case .wide: .headline
            case .small: .subheadline
            }
        return VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(line ?? " ").tabular()
            } icon: {
                Image(systemName: SpellLore.emblem(.impossibleDay))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(SpellID.impossibleDay.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .padding(.horizontal, size == .small ? 14 : 18)
        .padding(.bottom, size == .large ? 16 : 12)
    }
}

/// The arc scales with the tile, including stretched iPad rows. The light keeps its point size.
struct DaydreamArc: View {
    let size: SpellTileSize
    let minute: Int

    private func arc(in bounds: CGSize) -> CGRect {
        let design: (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) =
            switch size {
            case .large: (350, 204, 28, 128, 294, 100)
            case .wide: (350, 104, 30, 62, 290, 44)
            case .small: (169, 160, 16, 92, 137, 70)
            }
        let (width, height, left, baseline, span, rise) = design
        let x = bounds.width / width, y = bounds.height / height
        return CGRect(x: left * x, y: (baseline - rise) * y, width: span * x, height: rise * y)
    }

    var body: some View {
        GeometryReader { geometry in
            let rect = arc(in: geometry.size)
            let light = DaydreamTile.light(at: minute)
            let diameter: CGFloat = size == .large ? 26 : 19
            Path { path in
                path.addArc(
                    center: .zero, radius: 1, startAngle: .degrees(180), endAngle: .degrees(360),
                    clockwise: false,
                    transform: CGAffineTransform(
                        a: rect.width / 2, b: 0, c: 0,
                        d: rect.height, tx: rect.midX, ty: rect.maxY))
            }
            .stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [1, 6]))
            let glow = light.sun ? Color(hex: 0xFFD678).opacity(0.75) : Color(hex: 0xBECDFF).opacity(0.45)
            let colors = light.sun ? [Color(hex: 0xFFFBE8), Color(hex: 0xFFD36B)] : [.white, Color(hex: 0xC9D2EA)]
            Circle()
                .fill(
                    RadialGradient(
                        colors: colors, center: UnitPoint(x: 0.4, y: 0.38), startRadius: 0, endRadius: diameter * 0.7)
                )
                .frame(width: diameter, height: diameter)
                .background {
                    Circle().fill(
                        RadialGradient(
                            colors: [glow, .clear], center: .center, startRadius: 0, endRadius: diameter * 1.6)
                    )
                    .frame(width: diameter * 3.2, height: diameter * 3.2)
                }
                .position(x: rect.minX + rect.width * light.x, y: rect.minY + rect.height * light.y)
        }
        .transaction { $0.animation = nil }
        .accessibilityHidden(true)
    }
}

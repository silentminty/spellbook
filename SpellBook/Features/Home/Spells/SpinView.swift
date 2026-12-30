import SwiftUI
import UIKit

/// A slide projector with its own copy of the landing while the lamp is out. On iPhone the photo hangs in a room painted
/// in its colors; on iPad it fills the page, behind the tray.
struct SpinView: View {
    let startSpinning: Bool

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var isDragging = false

    @State private var held: SpinStore.Landing?
    @State private var holdsWall = false
    @State private var spinTask: Task<Void, Never>?
    @State private var started = false
    @State private var dragTurn = 0.0
    @State private var run: SpinRun?
    @State private var lastTick: ContinuousClock.Instant?
    @State private var stage: SpinStage
    @State private var flightAnchor = PhotoFlightAnchor()

    init(startSpinning: Bool) {
        self.startSpinning = startSpinning
        _stage = State(initialValue: startSpinning ? .melted : .lit)
    }

    private let isPad = UIDevice.current.userInterfaceIdiom == .pad
    /// The corners of the photo's opening.
    private var radius: CGFloat { isPad ? 0 : 6 }
    private var turn: Double {
        get { session.spin.trayTurn }
        nonmutating set { session.spin.trayTurn = newValue }
    }
    private var landing: SpinStore.Landing? { holdsWall ? held : session.spin.current }
    private var isSpinning: Bool { spinTask != nil }
    private var shown: SpinStage { reduceMotion ? .lit : stage }
    /// The photo is on its way from or to the Home tile.
    private var isAway: Bool { landing != nil && router.tilePhotoAway == landing?.photo.id }

    var body: some View {
        let slides = SpinTray.colors(from: session.spin.days)
        GeometryReader { geometry in
            let layout = layout(in: geometry)
            ZStack(alignment: .topLeading) {
                if !isPad {
                    if let landing {
                        wallGlow(landing, size: layout.wall.size)
                            .position(x: layout.wall.midX, y: layout.wall.midY)
                    }
                    beam(layout)
                }
                wall(layout)
                    .position(x: layout.wall.midX, y: layout.wall.midY)
                if isPad { beam(layout) }
                tray(slides: slides)
                    .frame(width: layout.tray.width, height: layout.tray.height)
                    .position(x: layout.tray.midX, y: layout.tray.midY)
                trayTouchArea(layout, pageWidth: geometry.size.width)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .background {
            ZStack {
                Color(hex: 0x08070C)
                if !isPad, let landing {
                    SpinRoom(thumbhash: landing.photo.thumbhash ?? landing.day.thumbhash)
                        .id(landing.photo.id)
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea()
        }
        .background { if isPad { keys } }
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .onAppear {
            session.spin.tileOpening = nil
            flightAnchor.cornerRadius = radius
            router.tileFlight?.arrive(at: flightAnchor)
            guard !started else { return }
            started = true
            if startSpinning { spin(alreadyDark: true) }
        }
        .debugFlight { openAllPhotos() }
        .onDisappear {
            // Home goes on showing this page's day, even if the app was reopened here.
            session.spin.tileOpening = nil
            guard let spinTask else { return }
            spinTask.cancel()
            self.spinTask = nil
            releaseWall()
            run = nil
            stage = .lit
        }
        .onChange(of: isDragging) {
            if !isDragging && !isSpinning { settleDrag() }
        }
    }

    private func layout(in geometry: GeometryProxy) -> SpinProjector.Layout {
        let size = geometry.size, insets = geometry.safeAreaInsets
        guard isPad else {
            let top = size.width < size.height ? max(0, 54 - geometry.frame(in: .global).minY) : 8
            return SpinProjector.Layout(size: size, top: top)
        }
        // The page goes on under the safe area and the buttons.
        let page = CGRect(
            x: -insets.leading, y: -insets.top, width: size.width + insets.leading + insets.trailing,
            height: size.height + insets.top + insets.bottom)
        return SpinProjector.Layout(page: page, bar: insets.bottom)
    }

    /// The space bar and the arrow keys spin.
    private var keys: some View {
        Group {
            Button("Spin again") { spin() }.keyboardShortcut(.space, modifiers: [])
            Button("Spin right") { spin(direction: -1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Spin left") { spin() }.keyboardShortcut(.leftArrow, modifiers: [])
        }
        .disabled(router.viewer != nil || router.showSearch)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func wall(_ layout: SpinProjector.Layout) -> some View {
        let size = layout.wall.size
        let screen = RoundedRectangle(cornerRadius: radius)
        return ZStack {
            screen.fill(landing?.color ?? Color(hex: 0x100E16))
            if let landing {
                Button {
                    guard !isSpinning else { return }
                    router.openViewer(landing.photo, in: session.timeline)
                } label: {
                    ZStack {
                        SpinWall(
                            landing: landing, size: size, photoBlur: shown.blur, caption: shown.caption,
                            captionPlace: layout.caption, isPad: isPad, flightAnchor: flightAnchor, isAway: isAway
                        )
                        .id(landing.photo.id)
                        .transition(.opacity)
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(accessibilityLabel(landing.day))
                // Not `disabled`, which would dim the photo during a spin.
                .allowsHitTesting(!isSpinning)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(screen)
        .background { PhotoFlightAnchorView(anchor: flightAnchor) }
    }

    private func wallGlow(_ landing: SpinStore.Landing, size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(landing.color.opacity(0.45))
            .frame(width: size.width, height: size.height)
            .blur(radius: 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func beam(_ layout: SpinProjector.Layout) -> some View {
        let color = Color(hex: 0xFFF3D6)
        // On iPad the beam crosses the photo, so it stays faint and is gone halfway up.
        let light =
            isPad
            ? Gradient(stops: [
                .init(color: color.opacity(0), location: 0.35), .init(color: color.opacity(0.34), location: 1),
            ])
            : Gradient(colors: [color.opacity(0.08), color.opacity(0.7)])
        return SpinBeam(layout: layout, reach: shown.reach)
            .fill(LinearGradient(gradient: light, startPoint: .top, endPoint: .bottom))
            .blur(radius: 7)
            .opacity(shown.beam * (landing == nil ? 0 : 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func tray(slides: [SpinTray.DayColor]) -> some View {
        TimelineView(.animation(paused: run == nil)) { _ in
            let position = run?.position(at: .now) ?? turn + dragTurn
            let index = SpinProjector.backSlide(at: position)
            let passingYear = slides.indices.contains(index) ? slides[index].year : nil
            let landingYear = landing.map { $0.day.dayKey / 10000 }
            SpinTray(
                slides: slides, turn: position, lift: shown.lift,
                year: run == nil ? landingYear : passingYear ?? landingYear,
                photo: shown.plainSlide ? nil : landing?.image, slideColor: landing?.color ?? .black,
                yearLine: isPad ? SpinProjector.padYear : SpinProjector.phoneYear
            )
            .onChange(of: index) { previous, current in
                guard run != nil else { return }
                let now = ContinuousClock.now
                let interval = lastTick?.duration(to: now).seconds ?? .infinity
                if SpinMotion.shouldTick(previousSlide: previous, slide: current, sinceLastTick: interval) {
                    lastTick = now
                    Haptics.tick()
                }
            }
        }
    }

    private func trayTouchArea(_ layout: SpinProjector.Layout, pageWidth: CGFloat) -> some View {
        // Leave the screen edges to the navigation controller's swipe-back gesture.
        let inset = max(24, layout.tray.minX)
        let width = max(0, pageWidth - 2 * inset)
        let height = layout.tray.width * SpinProjector.trayBottom / SpinProjector.traySize.width
        return Color.clear
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 5)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { value in
                        guard !isSpinning, !reduceMotion else { return }
                        let delta = value.translation
                        guard abs(delta.width) > abs(delta.height) else { return }
                        dragTurn = SpinMotion.dragTurn(horizontal: delta.width, width: layout.tray.width)
                    }
                    .onEnded { value in
                        let delta = value.translation
                        guard let direction = SpinMotion.direction(horizontal: delta.width, vertical: delta.height)
                        else {
                            settleDrag()
                            return
                        }
                        spin(direction: direction)
                    }
            )
            .allowsHitTesting(landing != nil && !isSpinning)
            .position(x: layout.tray.midX, y: layout.tray.minY + height / 2)
            .accessibilityHidden(true)
    }

    private var bottomBar: some View {
        HStack {
            BackOrb(action: backAction)
            Spacer()
            Button {
                spin()
            } label: {
                Text("Spin again").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(landing == nil)
            .opacity(landing == nil ? 0.5 : 1)
            Spacer()
            TimelineOrb {
                openAllPhotos()
            }
            .accessibilityLabel("All photos")
            .disabled(landing == nil)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
        // Not `disabled`, which would make the bar blink on every spin.
        .allowsHitTesting(!isSpinning)
    }

    /// The photo leaves the wall and flies into its tile.
    private func openAllPhotos() {
        guard let landing, !isSpinning else { return }
        Haptics.tick()
        router.flyToAllPhotos(
            landing.photo, from: flightAnchor, cornerRadius: radius,
            leaving: isPad ? .blur(thumbhash: landing.photo.thumbhash) : .color(landing.color),
            timeline: session.timeline, reduceMotion: reduceMotion)
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home else { return nil }
        return { backToTile() }
    }

    /// The photo leaves the wall and returns into the tile. The tray stays and fades with the page.
    private func backToTile() {
        router.leave(.spin, from: isSpinning ? nil : flightAnchor, reduceMotion: reduceMotion)
    }

    private func settleDrag() {
        withAnimation(.easeOut(duration: 0.2)) { dragTurn = 0 }
    }

    private func spin(direction: Double = 1, alreadyDark: Bool = false) {
        guard !isSpinning, alreadyDark || landing != nil else { return }
        held = session.spin.current
        holdsWall = true
        turn += dragTurn
        dragTurn = 0
        spinTask = Task {
            let animated = !reduceMotion
            if animated {
                if !alreadyDark {
                    withAnimation(.easeIn(duration: SpinMotion.lampOff)) {
                        stage.lift = 0
                        stage.beam = 0
                        stage.caption = 0
                    }
                    // The photo goes on melting while the tray gets going.
                    withAnimation(.easeInOut(duration: SpinMotion.melt)) {
                        stage.blur = SpinMotion.meltBlur
                    }
                    do { try await Task.sleep(for: .seconds(SpinMotion.lampOff)) } catch { return }
                }
                stage.reach = 0
                stage.plainSlide = true
                lastTick = nil
                let motion = SpinRun(start: .now, turn: turn, direction: direction)
                run = motion
                do { try await Task.sleep(until: motion.start + .seconds(SpinMotion.run), clock: .continuous) } catch {
                    return
                }
            }

            let result = await session.spin.spin()
            guard !Task.isCancelled else { return }
            if let run { turn = run.position(at: .now) }
            self.run = nil
            if animated {
                // One blurred photo turns into the other.
                withAnimation(.easeInOut(duration: SpinMotion.colorChange)) { releaseWall() }
                stage.plainSlide = false
                if result != nil { Haptics.firmTap() }
                do { try await reveal() } catch { return }
            } else {
                stage = .lit
                withAnimation(.easeInOut(duration: SpinMotion.lampOn)) { releaseWall() }
                if result != nil { Haptics.firmTap() }
                do { try await Task.sleep(for: .seconds(SpinMotion.lampOn)) } catch { return }
            }
            spinTask = nil
            if voiceOver, result != nil, let landing {
                AccessibilityNotification.Announcement(accessibilityLabel(landing.day)).post()
            }
        }
    }

    /// Changes the slide: it pops up, the beam reaches the wall, the photo sharpens, then the date.
    private func reveal() async throws {
        let start = ContinuousClock.now
        func wait(until seconds: Double) async throws {
            try await Task.sleep(until: start + .seconds(seconds), clock: .continuous)
        }
        withAnimation(.spring(duration: 0.3, bounce: 0.45)) { stage.lift = 1 }
        try await wait(until: SpinMotion.beamOn)
        withAnimation(.easeOut(duration: 0.1)) {
            stage.beam = 1
            stage.reach = 1
        }
        try await wait(until: SpinMotion.sharpen)
        withAnimation(.easeOut(duration: SpinMotion.reveal - SpinMotion.sharpen)) {
            stage.blur = 0
        }
        try await wait(until: SpinMotion.captionOn)
        withAnimation(.easeOut(duration: SpinMotion.reveal - SpinMotion.captionOn)) { stage.caption = 1 }
        try await wait(until: SpinMotion.reveal)
    }

    private func releaseWall() {
        holdsWall = false
        held = nil
    }

    private func accessibilityLabel(_ day: SpinRules.Day) -> String {
        [
            LocalClock.string(day.date, .weekdayLong), LocalClock.string(day.date, .dateLong), day.city,
            SpellSubtitle.spinCount(day),
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The light from the raised slide to the wall's bottom edge, grown from the slide by `reach`.
nonisolated private struct SpinBeam: Shape {
    let layout: SpinProjector.Layout
    var reach: Double

    var animatableData: Double {
        get { reach }
        set { reach = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let start = layout.beamStart
        let half = layout.beamHalfWidth + (layout.beamEndHalfWidth - layout.beamHalfWidth) * reach
        let y = start.y + (layout.beamEnd - start.y) * reach
        var path = Path()
        path.addLines([
            CGPoint(x: start.x - half, y: y), CGPoint(x: start.x + half, y: y),
            CGPoint(x: start.x + layout.beamHalfWidth, y: start.y),
            CGPoint(x: start.x - layout.beamHalfWidth, y: start.y),
        ])
        path.closeSubpath()
        return path
    }
}

private struct SpinWall: View {
    let landing: SpinStore.Landing
    let size: CGSize
    let photoBlur: Double
    let caption: Double
    /// The date's distance from the left and bottom edges.
    let captionPlace: CGPoint
    /// The photo fills the page, with the tray in front of it.
    let isPad: Bool
    let flightAnchor: PhotoFlightAnchor
    let isAway: Bool
    @State private var face: CGRect?
    /// The full-size photo, where the preview would be stretched.
    @State private var sharp: UIImage?
    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pose: PhotoFlightPose? {
        guard let image = landing.image else { return nil }
        let center = CGPoint(x: 0.5, y: 0.5)
        let known = (face ?? KnownFaces.known(in: image)).map { CGPoint(x: $0.midX, y: $0.midY) }
        // A face stays clear of the tray.
        let anchor = isPad && known != nil ? CGPoint(x: 0.5, y: 0.36) : center
        return PhotoFlightPose(
            assetID: landing.photo.id, image: sharp ?? image,
            frame: SpinProjector.fillRect(
                image: image.size, in: CGRect(origin: .zero, size: size), focus: known ?? center, anchor: anchor))
    }

    /// The size to load the full-size photo at, when the preview would be stretched. Only on iPad.
    private var sharperPixels: Int? {
        guard isPad, landing.photo.isImage, let image = landing.image, let pose else { return nil }
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        return PeoplePortraitPlacement.sharperPixels(preview: pixels, frame: pose.frame.size, scale: displayScale)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let pose {
                let image = pose.image, crop = pose.frame
                Image(uiImage: image)
                    .resizable()
                    .frame(width: crop.width, height: crop.height)
                    .position(x: crop.midX, y: crop.midY)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .blur(radius: photoBlur, opaque: true)
                    .opacity(isAway ? 0 : 1)
                    .transition(.opacity)
            }
            if !isPad {
                Rectangle()
                    .fill(
                        RadialGradient(
                            colors: [.white.opacity(0.16), .clear, .black.opacity(0.38)],
                            center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: size.height * 0.66))
            }
            Rectangle()
                .fill(LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom))
                .frame(height: size.height * (isPad ? 0.55 : 0.43))
                .opacity(caption)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalClock.string(landing.day.date, .dateLong))
                    .titleStyle(isPad ? 48 : 38)
                Text(
                    [
                        LocalClock.string(landing.day.date, .weekdayLong), landing.day.city,
                        SpellSubtitle.spinCount(landing.day),
                    ].compactMap { $0 }.joined(separator: " · ")
                )
                .font((isPad ? Font.subheadline : .footnote).weight(.medium))
                .foregroundStyle(.white.opacity(0.86))
                .lineLimit(2).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, captionPlace.x).padding(.bottom, captionPlace.y)
            .opacity(caption)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeOut(duration: SpinMotion.lampOn), value: landing.image != nil)
        .onChange(of: pose, initial: true) { flightAnchor.pose = pose }
        .task(id: landing.image.map(ObjectIdentifier.init)) {
            guard let image = landing.image else {
                face = nil
                return
            }
            let detected = await KnownFaces.largest(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: SpinMotion.lampOn)) { face = detected }
        }
        .task(id: sharperPixels) {
            guard let pixels = sharperPixels else { return }
            do {
                // After the spin, and not for a day that is only passed.
                try await Task.sleep(for: .milliseconds(600))
                let full = try await session.pipeline.image(landing.photo.id, .fullsize, maxPixel: pixels)
                try Task.checkCancellation()
                sharp = full
            } catch {
                // Canceled, or it couldn't be loaded: the preview stays.
            }
        }
    }
}

/// The room around the photo on iPhone, painted in the photo's own colors and dim enough for the projector's light.
private struct SpinRoom: View {
    let thumbhash: String?

    var body: some View {
        let paint = SpinProjector.paint(
            thumbhash.flatMap { Thumbhash.decode(base64: $0) }.map(Palette.photoColors) ?? [])
        ZStack {
            Color(hex: 0x1D1820)
            wash(paint.floor, 0.95, at: UnitPoint(x: 0.5, y: 1.06), reach: 0.65)
            wash(paint.right, 0.68, at: UnitPoint(x: 0.96, y: 0.22), reach: 0.7)
            wash(paint.left, 0.72, at: UnitPoint(x: 0.08, y: 0.04), reach: 0.72)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func wash(_ color: UInt32, _ strength: Double, at center: UnitPoint, reach: CGFloat) -> some View {
        EllipticalGradient(
            colors: [Color(hex: color).opacity(strength), Color(hex: color).opacity(0)], center: center,
            startRadiusFraction: 0, endRadiusFraction: reach)
    }
}

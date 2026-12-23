import SwiftUI
import UIKit

/// A slide projector with its own copy of the landing while the lamp is out.
struct SpinView: View {
    let startSpinning: Bool

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var isDragging = false

    @State private var held: SpinStore.Landing?
    @State private var holdsWall = false
    @State private var spinTask: Task<Void, Never>?
    @State private var started = false
    @State private var turn = 0.0
    @State private var dragTurn = 0.0
    @State private var run: Run?
    @State private var lastTick: ContinuousClock.Instant?
    @State private var stage: Stage

    /// What the projector shows. The parts come on one after another when a slide lands.
    private struct Stage {
        /// The photo melted into its own color: 0 is the clear photo, 1 is only the color.
        var tint: Double
        var blur: Double
        var lift: Double
        var beam: Double
        /// How far the beam has got from the slide (0) to the wall (1).
        var reach: Double
        var caption: Double
        /// The tray's slide shows only the photo's color while the tray runs.
        var plainSlide: Bool

        static let lit = Stage(tint: 0, blur: 0, lift: 1, beam: 1, reach: 1, caption: 1, plainSlide: false)
        static let melted = Stage(tint: 1, blur: SpinMotion.meltBlur, lift: 0, beam: 0, reach: 0, caption: 0, plainSlide: true)
    }

    private struct Run {
        let start: ContinuousClock.Instant
        let turn: Double
        let direction: Double

        func position(at now: ContinuousClock.Instant) -> Double {
            turn + SpinMotion.travel(elapsed: start.duration(to: now).seconds, direction: direction)
        }
    }

    init(startSpinning: Bool) {
        self.startSpinning = startSpinning
        _stage = State(initialValue: startSpinning ? .melted : .lit)
    }

    private var landing: SpinStore.Landing? { holdsWall ? held : session.spin.current }
    private var isSpinning: Bool { spinTask != nil }
    private var shown: Stage { reduceMotion ? .lit : stage }

    var body: some View {
        let slides = SpinTray.colors(from: session.spin.days)
        GeometryReader { geometry in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let phoneTop = geometry.size.width < geometry.size.height ? max(0, 54 - geometry.frame(in: .global).minY) : 8
            let top = isPad ? 12 : phoneTop
            let layout = SpinProjector.Layout(size: geometry.size, top: top, isPad: isPad)
            ZStack(alignment: .topLeading) {
                if let landing {
                    wallGlow(landing, size: layout.wall.size)
                        .position(x: layout.wall.midX, y: layout.wall.midY)
                }
                beam(layout)
                    .opacity(shown.beam * (landing == nil ? 0 : 1))
                wall(size: layout.wall.size)
                    .position(x: layout.wall.midX, y: layout.wall.midY)
                tray(slides: slides)
                    .frame(width: layout.tray.width, height: layout.tray.height)
                    .position(x: layout.tray.midX, y: layout.tray.midY)
                trayTouchArea(layout, pageWidth: geometry.size.width)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .background(Color(hex: 0x08070C).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .onAppear {
            guard !started else { return }
            started = true
            if startSpinning { spin(alreadyDark: true) }
        }
        .onDisappear {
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

    private func wall(size: CGSize) -> some View {
        let screen = RoundedRectangle(cornerRadius: 6)
        return ZStack {
            screen.fill(landing?.color ?? Color(hex: 0x100E16))
            if let landing {
                Button {
                    guard !isSpinning else { return }
                    router.openViewer(landing.photo, in: session.library.assets, followsTimeline: true)
                } label: {
                    ZStack {
                        SpinWall(landing: landing, size: size, photoBlur: shown.blur, tint: shown.tint, caption: shown.caption)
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
        return SpinBeam(layout: layout, reach: shown.reach)
        .fill(LinearGradient(colors: [color.opacity(0.08), color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
        .blur(radius: 7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func tray(slides: [SpinTray.DayColor]) -> some View {
        TimelineView(.animation(paused: run == nil)) { _ in
            let position = run?.position(at: .now) ?? turn + dragTurn
            let index = SpinProjector.backSlide(at: position)
            let passingYear = slides.indices.contains(index) ? slides[index].year : nil
            let landingYear = landing.map { $0.day.dayKey / 10000 }
            SpinTray(slides: slides, turn: position, lift: shown.lift,
                     year: run == nil ? landingYear : passingYear ?? landingYear, photo: shown.plainSlide ? nil : landing?.image, slideColor: landing?.color ?? .black)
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
                        guard let direction = SpinMotion.direction(horizontal: delta.width, vertical: delta.height) else {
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
            BackOrb()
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
                guard let date = landing?.day.date, !isSpinning else { return }
                Haptics.tick()
                withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(on: date) }
            }
            .accessibilityLabel("All photos")
            .disabled(landing == nil)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
        // Not `disabled`, which would make the bar blink on every spin.
        .allowsHitTesting(!isSpinning)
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
                        stage.tint = 1
                        stage.blur = SpinMotion.meltBlur
                    }
                    do { try await Task.sleep(for: .seconds(SpinMotion.lampOff)) } catch { return }
                }
                stage.reach = 0
                stage.plainSlide = true
                lastTick = nil
                let motion = Run(start: .now, turn: turn, direction: direction)
                run = motion
                do { try await Task.sleep(until: motion.start + .seconds(SpinMotion.run), clock: .continuous) }
                catch { return }
            }

            let result = await session.spin.spin()
            guard !Task.isCancelled else { return }
            if let run { turn = run.position(at: .now) }
            self.run = nil
            if animated {
                // One color turns into the other.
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

    /// Changes the slide: it pops up, the beam reaches the wall, the photo sharpens out of its color, then the date.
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
            stage.tint = 0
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
        [LocalClock.string(day.date, .weekdayLong), LocalClock.string(day.date, .dateLong), day.city,
         SpellSubtitle.spinCount(day)].compactMap { $0 }.joined(separator: ", ")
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
        let half = layout.beamHalfWidth + (layout.wall.width / 2 - layout.beamHalfWidth) * reach
        let y = start.y + (layout.wall.maxY - start.y) * reach
        var path = Path()
        path.addLines([CGPoint(x: start.x - half, y: y), CGPoint(x: start.x + half, y: y),
                       CGPoint(x: start.x + layout.beamHalfWidth, y: start.y),
                       CGPoint(x: start.x - layout.beamHalfWidth, y: start.y)])
        path.closeSubpath()
        return path
    }
}

private struct SpinWall: View {
    let landing: SpinStore.Landing
    let size: CGSize
    let photoBlur: Double
    let tint: Double
    let caption: Double
    @State private var face: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = landing.image {
                let focus = face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
                let crop = SpinProjector.fillRect(image: image.size, in: CGRect(origin: .zero, size: size), focus: focus)
                Image(uiImage: image)
                    .resizable()
                    .frame(width: crop.width, height: crop.height)
                    .position(x: crop.midX, y: crop.midY)
                    .blur(radius: photoBlur)
                    .transition(.opacity)
            }
            Rectangle().fill(landing.color).opacity(tint)
            Rectangle()
                .fill(RadialGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.38)],
                                     center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: size.height * 0.66))
            Rectangle()
                .fill(LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom))
                .frame(height: size.height * 0.43)
                .opacity(caption)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalClock.string(landing.day.date, .dateLong))
                    .titleStyle(38)
                Text([LocalClock.string(landing.day.date, .weekdayLong), landing.day.city,
                      SpellSubtitle.spinCount(landing.day)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(2).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 16).padding(.bottom, 15)
            .opacity(caption)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeOut(duration: SpinMotion.lampOn), value: landing.image != nil)
        .task(id: landing.image.map(ObjectIdentifier.init)) {
            guard let image = landing.image else {
                face = nil
                return
            }
            let detected = await FaceAligner.largestFace(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: SpinMotion.lampOn)) { face = detected }
        }
    }
}

private extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

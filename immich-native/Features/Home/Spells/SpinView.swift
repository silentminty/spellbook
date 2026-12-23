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
    @State private var lamp: Double
    @State private var lift: Double
    @State private var photoBlur = 0.0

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
        _lamp = State(initialValue: startSpinning ? 0 : 1)
        _lift = State(initialValue: startSpinning ? 0 : 1)
    }

    private var landing: SpinStore.Landing? { holdsWall ? held : session.spin.current }
    private var isSpinning: Bool { spinTask != nil }
    private var light: Double { reduceMotion ? 1 : lamp }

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
                        .opacity(light)
                }
                beam(layout)
                    .opacity(light * (landing == nil ? 0 : 1))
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
            lamp = 1
            lift = 1
            photoBlur = 0
        }
        .onChange(of: isDragging) {
            if !isDragging && !isSpinning { settleDrag() }
        }
    }

    private func wall(size: CGSize) -> some View {
        let screen = RoundedRectangle(cornerRadius: 6)
        return ZStack {
            screen.fill(Color(hex: 0x100E16))
            if let landing {
                Button {
                    guard !isSpinning else { return }
                    router.openViewer(landing.photo, in: session.library.assets, followsTimeline: true)
                } label: {
                    ZStack {
                        SpinWall(landing: landing, size: size, photoBlur: reduceMotion ? 0 : photoBlur)
                            .id(landing.photo.id)
                            .transition(.opacity)
                    }
                    .frame(width: size.width, height: size.height)
                    .opacity(light)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(accessibilityLabel(landing.day))
                // Not `disabled`, which would dim the photo while the lamp comes on.
                .allowsHitTesting(!isSpinning)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(screen)
    }

    private func wallGlow(_ landing: SpinStore.Landing, size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill((SpinTray.color(of: landing.photo.thumbhash ?? landing.day.thumbhash) ?? Color(hex: 0xC9AC88))
                .opacity(0.45))
            .frame(width: size.width, height: size.height)
            .blur(radius: 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func beam(_ layout: SpinProjector.Layout) -> some View {
        let color = Color(hex: 0xFFF3D6)
        return Path { path in
            path.move(to: CGPoint(x: layout.wall.minX, y: layout.wall.maxY))
            path.addLine(to: CGPoint(x: layout.wall.maxX, y: layout.wall.maxY))
            path.addLine(to: CGPoint(x: layout.beamStart.x + layout.beamHalfWidth, y: layout.beamStart.y))
            path.addLine(to: CGPoint(x: layout.beamStart.x - layout.beamHalfWidth, y: layout.beamStart.y))
            path.closeSubpath()
        }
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
            SpinTray(slides: slides, turn: position, lift: reduceMotion ? 1 : lift,
                     year: run == nil ? landingYear : passingYear ?? landingYear, photo: landing?.image)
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
                        lamp = 0
                        lift = 0
                    }
                    do { try await Task.sleep(for: .seconds(SpinMotion.lampOff)) } catch { return }
                }
                photoBlur = 9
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
                releaseWall()
                if result != nil { Haptics.firmTap() }
                withAnimation(.easeOut(duration: SpinMotion.lampOn)) {
                    lamp = 1
                    lift = 1
                    photoBlur = 0
                }
            } else {
                lamp = 1
                lift = 1
                withAnimation(.easeInOut(duration: SpinMotion.lampOn)) { releaseWall() }
                if result != nil { Haptics.firmTap() }
            }
            do { try await Task.sleep(for: .seconds(SpinMotion.lampOn)) } catch { return }
            spinTask = nil
            if voiceOver, result != nil, let landing {
                AccessibilityNotification.Announcement(accessibilityLabel(landing.day)).post()
            }
        }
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

private struct SpinWall: View {
    let landing: SpinStore.Landing
    let size: CGSize
    let photoBlur: Double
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
            Rectangle()
                .fill(RadialGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.38)],
                                     center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: size.height * 0.66))
            Rectangle()
                .fill(LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom))
                .frame(height: size.height * 0.43)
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

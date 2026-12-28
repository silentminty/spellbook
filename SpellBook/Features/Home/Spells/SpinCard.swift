import SwiftUI

/// The slide projector on the current landing.
struct SpinCard: View {
    let size: SpellTileSize
    let today: Date

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionRests) private var rests
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var slides: [SpinTray.DayColor] = []
    @State private var appeared = false
    @State private var visible = false
    /// The old day, kept on the tile while the tray runs.
    @State private var held: Slide?
    @State private var holds = false
    @State private var picking = false
    @State private var stage = SpinStage.lit
    @State private var tile = SpellTile()
    @State private var run: SpinRun?
    @State private var spinTask: Task<Void, Never>?

    private var turn: Double {
        get { session.spin.trayTurn }
        nonmutating set { session.spin.trayTurn = newValue }
    }

    private struct Slide {
        let id: String
        let dayKey: Int
        let image: UIImage?
        let thumbhash: String?
        let color: Color
    }

    /// At launch, the photo from last time until the first spin melts it away. Nil only before the first landing ever:
    /// the tile then glows like a warm lamp.
    private var slide: Slide? {
        if holds { return held }
        let spin = session.spin
        if spin.tileOpening == .firstDay, let last = spin.lastPhoto {
            return Slide(
                id: last.id, dayKey: last.dayKey, image: spin.lastImage, thumbhash: last.thumbhash,
                color: SpinTray.color(of: last.thumbhash) ?? SpinTray.plainColor)
        }
        return spin.current.map {
            Slide(
                id: $0.photo.id, dayKey: $0.day.dayKey, image: $0.image, thumbhash: $0.photo.thumbhash, color: $0.color)
        }
    }
    private var shown: SpinStage {
        if reduceMotion { return .lit }
        return spinTask == nil && session.spin.tileOpening == .firstDay && session.spin.lastPhoto == nil
            ? .tileMelted : stage
    }
    private var shouldSpin: Bool {
        appeared && visible && !rests && scenePhase == .active && router.viewer == nil
            && session.spin.tileOpening != nil && session.spin.current != nil
    }
    /// A spin under way is cut short: Home is being arranged, or nobody sees it behind another section. While Home
    /// scrolls, or a page comes over it, it plays its last seconds; stopping it there would show as a jump.
    private var cutsShort: Bool { router.arrangingHome || router.section != .home }

    var body: some View {
        let slide = slide
        let line = slide.map { SpellSubtitle.spinAge(LocalClock.dateFromDayKey($0.dayKey), today: today) }
        let photo = slide?.image ?? slide?.thumbhash.flatMap(Thumbhash.image(base64:))
        Button(action: cast) {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let tray = SpinProjector.tileTray(size, size: geometry.size)
                    let _ = describeTile(slide, line: line, box: geometry.size, tray: tray)
                    // The stack keeps the crossfade to the photo, so the tray in front stays solid.
                    ZStack {
                        SpinTilePhoto(photo: photo, fullImage: slide?.image, size: geometry.size)
                            .id(slide?.id)
                            .transition(.opacity)
                    }
                    .background { if let slide { slide.color } else { SpinLampGlow() } }
                    .blur(radius: shown.blur, opaque: true)
                    .overlay { SpellPhotoShade() }
                    .overlay(alignment: .topLeading) {
                        trayView(slide, photo: photo)
                            .frame(width: tray.width, height: tray.height)
                            .position(x: tray.midX, y: tray.midY)
                    }
                }
                .animation(.easeOut(duration: SpinMotion.lampOn), value: slide?.id)
                .overlay(alignment: .bottomLeading) {
                    paddedTitle(line)
                }
            }
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .spin)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spin" + (line.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .onChange(of: session.spin.daysRevision, initial: true) {
            slides = SpinTray.colors(from: session.spin.days)
        }
        .onScrollVisibilityChange(threshold: 0.4) { visible = $0 }
        .onAppear { appeared = true }
        .onDisappear {
            appeared = false
            stopSpin()
        }
        .onChange(of: scenePhase) { if scenePhase == .background { stopSpin() } }
        .onChange(of: cutsShort) { if cutsShort { stopSpin() } }
        .onChange(of: shouldSpin, initial: true) { if shouldSpin { openingSpin() } }
    }

    /// Stands still except during the spin that follows opening the app.
    private func trayView(_ slide: Slide?, photo: UIImage?) -> some View {
        TimelineView(.animation(paused: run == nil)) { _ in
            let position = run?.position(at: .now) ?? turn
            let index = SpinProjector.backSlide(at: position)
            let year = slide.map { $0.dayKey / 10000 }
            SpinTray(
                slides: slides, turn: position, lift: shown.lift,
                year: run != nil && slides.indices.contains(index) ? slides[index].year : year,
                photo: shown.plainSlide ? nil : photo, slideColor: slide?.color ?? .black)
        }
    }

    /// Each time the app is opened, the tile spins once onto a day it hasn't shown. No haptics: nobody pushed it.
    private func openingSpin() {
        guard spinTask == nil, let opening = session.spin.tileOpening else { return }
        let animated = !reduceMotion
        // The photo on the tile melts away. Only the first launch ever has none.
        let melts = opening == .newDay || session.spin.lastPhoto != nil
        if melts {
            held = slide
            holds = true
        }
        picking = opening == .newDay
        if animated, !melts { stage = .tileMelted }
        spinTask = Task {
            if animated, melts {
                withAnimation(.easeIn(duration: SpinMotion.tileLampOff)) {
                    stage.lift = 0
                    stage.caption = 0
                }
                withAnimation(.easeInOut(duration: SpinMotion.tileMelt)) {
                    stage.blur = SpinMotion.tileBlur
                }
                do { try await Task.sleep(for: .seconds(SpinMotion.tileLampOff)) } catch { return }
                stage.plainSlide = true
            }
            let motion = SpinRun(start: .now, turn: turn, direction: 1, duration: SpinMotion.tileRun)
            if animated { run = motion }
            // Pick before the tray runs: the checked day is usually waiting, and a library refresh could still replace it.
            if opening == .newDay {
                await session.spin.spin()
                guard !Task.isCancelled else { return }
                picking = false
            }
            if animated {
                do { try await Task.sleep(until: motion.start + .seconds(motion.duration), clock: .continuous) } catch {
                    return
                }
                turn = motion.position(at: .now)
                run = nil
            }
            withAnimation(.easeInOut(duration: SpinMotion.tileColorChange)) { release() }
            if animated {
                stage.plainSlide = false
                withAnimation(.spring(duration: 0.3, bounce: 0.45)) { stage.lift = 1 }
                do { try await Task.sleep(for: .seconds(SpinMotion.tileSharpen)) } catch { return }
                let rest = SpinMotion.tileReveal - SpinMotion.tileSharpen
                withAnimation(.easeOut(duration: rest)) {
                    stage.blur = 0
                    stage.caption = 1
                }
                do { try await Task.sleep(for: .seconds(rest)) } catch { return }
            }
            spinTask = nil
        }
        session.spin.tileOpening = nil
    }

    private func stopSpin() {
        guard let spinTask else { return }
        spinTask.cancel()
        self.spinTask = nil
        run = nil
        picking = false
        release()
        stage = .lit
    }

    private func release() {
        holds = false
        held = nil
    }

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile(_ slide: Slide?, line: String?, box: CGSize, tray: CGRect) {
        tile.anchor.cornerRadius = size.radius
        tile.anchor.companion = tray
        // The photo finds its face by itself, so the flight asks for the crop when it needs it.
        tile.anchor.refresh = { [weak anchor = tile.anchor, id = slide?.id, image = slide?.image] in
            guard let id, let image else {
                anchor?.pose = nil
                return
            }
            anchor?.pose = PhotoFlightPose(
                assetID: id, image: image,
                frame: SpinTilePhoto.crop(image, face: KnownFaces.known(in: image), size: box))
        }
        tile.cover = AnyView(SpellPhotoShade().overlay(alignment: .bottomLeading) { paddedTitle(line) })
        tile.companion = AnyView(
            SpinTray(
                slides: slides, turn: turn, year: slide.map { $0.dayKey / 10000 }, photo: slide?.image,
                slideColor: slide?.color ?? .black))
    }

    private func paddedTitle(_ line: String?) -> some View {
        titleBlock(line)
            .padding(.horizontal, size == .small ? 14 : 18)
            .padding(.bottom, size == .large ? 16 : 12)
    }

    private func titleBlock(_ line: String?) -> some View {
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
                Image(systemName: SpellLore.emblem(.spin))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            .opacity(shown.caption)
            Text(SpellID.spin.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }

    private func cast() {
        // The page opens on the tile's photo. Only a tile that has none yet, or is still picking one, starts a spin.
        let spins = session.spin.current == nil || picking
        let showsLanding = slide?.id == session.spin.current?.photo.id
        router.open(outOf: padHoleObject) {
            SpellCaster.openSpin(startSpinning: spins, from: spins || !showsLanding ? nil : tile, router: router)
        }
    }
}

/// The projector's lamp, warm in the dark, before there is any photo to show.
private struct SpinLampGlow: View {
    var body: some View {
        GeometryReader { geometry in
            RadialGradient(
                colors: [Color(hex: 0xF0B565), Color(hex: 0x9A5426), Color(hex: 0x2A1610)],
                center: UnitPoint(x: 0.72, y: 0.62), startRadius: 0,
                endRadius: max(geometry.size.width, geometry.size.height) * 0.8)
        }
    }
}

private struct SpinTilePhoto: View {
    let photo: UIImage?
    let fullImage: UIImage?
    let size: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var face: CGRect?

    static func crop(_ photo: UIImage, face: CGRect?, size: CGSize) -> CGRect {
        let center = CGPoint(x: 0.5, y: 0.5)
        return SpinProjector.fillRect(
            image: photo.size, in: CGRect(origin: .zero, size: size),
            focus: face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? center,
            // Leave room for the title and tray below the face.
            anchor: face == nil ? center : CGPoint(x: 0.5, y: 0.35))
    }

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let photo {
                    let crop = Self.crop(photo, face: face ?? KnownFaces.known(in: fullImage), size: size)
                    Image(uiImage: photo)
                        .resizable()
                        .frame(width: crop.width, height: crop.height)
                        .position(x: crop.midX, y: crop.midY)
                }
            }
            .clipped()
            .task(id: fullImage.map(ObjectIdentifier.init)) {
                guard let fullImage else { return }
                let detected = await KnownFaces.largest(in: fullImage)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: SpinMotion.lampOn)) { face = detected }
            }
    }
}

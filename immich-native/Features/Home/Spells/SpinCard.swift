import SwiftUI

/// The Bento projector and the Book's still illustration share the current landing.
struct SpinCard: View {
    let size: SpellTileSize
    let today: Date

    @Environment(Session.self) private var session
    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        if bookArt {
            SpinBookArt(size: size, day: session.spin.current?.day, days: session.spin.days)
        } else {
            SpinTile(size: size, today: today)
        }
    }
}

private struct SpinTile: View {
    let size: SpellTileSize
    let today: Date

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slides: [SpinTray.DayColor] = []
    @State private var appeared = false
    @State private var visible = false
    /// The old day, kept on the tile while the tray runs.
    @State private var held: Slide?
    @State private var holds = false
    @State private var picking = false
    @State private var stage = SpinStage.lit
    @State private var turn = 0.0
    @State private var run: SpinRun?
    @State private var spinTask: Task<Void, Never>?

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
            return Slide(id: last.id, dayKey: last.dayKey, image: spin.lastImage, thumbhash: last.thumbhash,
                         color: SpinTray.color(of: last.thumbhash) ?? SpinTray.plainColor)
        }
        return spin.current.map {
            Slide(id: $0.photo.id, dayKey: $0.day.dayKey, image: $0.image, thumbhash: $0.photo.thumbhash, color: $0.color)
        }
    }
    private var shown: SpinStage {
        if reduceMotion { return .lit }
        return spinTask == nil && session.spin.tileOpening == .firstDay && session.spin.lastPhoto == nil ? .melted : stage
    }
    private var shouldSpin: Bool {
        appeared && visible && scenePhase == .active && router.viewer == nil
            && session.spin.tileOpening != nil && session.spin.current != nil
    }

    var body: some View {
        let slide = slide
        let line = slide.map { SpellSubtitle.spinAge(LocalClock.dateFromDayKey($0.dayKey), today: today) }
        let photo = slide?.image ?? slide?.thumbhash.flatMap(Thumbhash.image(base64:))
        Button(action: cast) {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let tray = SpinProjector.tileTray(size, size: geometry.size)
                    // The stack keeps the crossfade to the photo, so the tray in front stays solid.
                    ZStack {
                        SpinTilePhoto(photo: photo, fullImage: slide?.image, size: geometry.size)
                            .id(slide?.id)
                            .transition(.opacity)
                    }
                        .blur(radius: shown.blur)
                        .overlay { (slide?.color ?? .clear).opacity(shown.tint) }
                        .background { if let slide { slide.color } else { SpinLampGlow() } }
                        .overlay { SpellPhotoShade() }
                        .overlay(alignment: .topLeading) {
                            trayView(slide, photo: photo)
                                .frame(width: tray.width, height: tray.height)
                                .position(x: tray.midX, y: tray.midY)
                        }
                }
                .animation(.easeOut(duration: SpinMotion.lampOn), value: slide?.id)
                .overlay(alignment: .bottomLeading) {
                    titleBlock(line)
                        .padding(.horizontal, size == .small ? 14 : 18)
                        .padding(.bottom, size == .large ? 16 : 12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Spin" + (line.map { ": \($0)" } ?? ""))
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
        .onChange(of: shouldSpin, initial: true) { if shouldSpin { openingSpin() } }
    }

    /// Stands still except during the spin that follows opening the app.
    private func trayView(_ slide: Slide?, photo: UIImage?) -> some View {
        TimelineView(.animation(paused: run == nil)) { _ in
            let position = run?.position(at: .now) ?? turn
            let index = SpinProjector.backSlide(at: position)
            let year = slide.map { $0.dayKey / 10000 }
            SpinTray(slides: slides, turn: position, lift: shown.lift,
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
        if animated, !melts { stage = .melted }
        spinTask = Task {
            if animated, melts {
                withAnimation(.easeIn(duration: SpinMotion.tileLampOff)) {
                    stage.lift = 0
                    stage.caption = 0
                }
                withAnimation(.easeInOut(duration: SpinMotion.tileMelt)) {
                    stage.tint = 1
                    stage.blur = SpinMotion.meltBlur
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
                do { try await Task.sleep(until: motion.start + .seconds(motion.duration), clock: .continuous) } catch { return }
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
                    stage.tint = 0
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

    private func titleBlock(_ line: String?) -> some View {
        let font: Font = switch size {
        case .large: .title3
        case .wide: .headline
        case .small: .subheadline
        }
        return VStack(alignment: .leading, spacing: 4) {
            Label { Text(line ?? " ").tabular() } icon: { Image(systemName: SpellLore.emblem(.spin)) }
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
        SpellCaster.openSpin(startSpinning: session.spin.current == nil || picking, router: router)
    }
}

/// The projector's lamp, warm in the dark, before there is any photo to show.
private struct SpinLampGlow: View {
    var body: some View {
        GeometryReader { geometry in
            RadialGradient(colors: [Color(hex: 0xF0B565), Color(hex: 0x9A5426), Color(hex: 0x2A1610)],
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

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let photo {
                    let center = CGPoint(x: 0.5, y: 0.5)
                    let focus = face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? center
                    // Leave room for the title and tray below the face.
                    let anchor = face == nil ? center : CGPoint(x: 0.5, y: 0.35)
                    let crop = SpinProjector.fillRect(image: photo.size, in: CGRect(origin: .zero, size: size),
                                                      focus: focus, anchor: anchor)
                    Image(uiImage: photo)
                        .resizable()
                        .frame(width: crop.width, height: crop.height)
                        .position(x: crop.midX, y: crop.midY)
                }
            }
            .clipped()
            .task(id: fullImage.map(ObjectIdentifier.init)) {
                guard let fullImage else { return }
                let detected = await FaceAligner.largestFace(in: fullImage)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: SpinMotion.lampOn)) { face = detected }
            }
    }
}

/// The Book keeps its reels as a picture. The Book's page handles casting.
private struct SpinBookArt: View {
    let size: SpellTileSize
    let day: SpinRules.Day?
    let days: [SpinRules.Day]

    var body: some View {
        SpellCardShell(size: size) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(SpellID.spin.title).font(.headline.weight(.heavy)).foregroundStyle(.white)
                    Text(SpellSubtitle.spin).font(.footnote).foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, size.chipClearance)
                Spacer(minLength: 0)
                if let day {
                    let date = LocalClock.calendar.dateComponents([.month, .day], from: day.date)
                    let year = day.dayKey / 10000
                    let oldest = days.first.map { $0.dayKey / 10000 } ?? year
                    let newest = days.last.map { $0.dayKey / 10000 } ?? year
                    let years = [year == oldest ? newest : year - 1, year, year == newest ? oldest : year + 1]
                    HStack(spacing: 8) {
                        Reel(items: years.map(String.init), index: 1)
                        Reel(items: LocalClock.calendar.shortMonthSymbols, index: (date.month ?? 1) - 1)
                        Reel(items: (1...31).map(String.init), index: (date.day ?? 1) - 1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
    }
}

/// One reel: the current value with its neighbors above and below, dimmed.
private struct Reel: View {
    let items: [String]
    let index: Int

    var body: some View {
        VStack(spacing: 2) {
            Text(item(index - 1)).font(.footnote).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
            Text(item(index)).font(.title2.weight(.heavy)).foregroundStyle(.white)
            Text(item(index + 1)).font(.footnote).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
        }
        .tabular()
        .lineLimit(1).minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(width: 88, height: 80)
        .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func item(_ i: Int) -> String {
        items[(i + items.count) % items.count]
    }
}

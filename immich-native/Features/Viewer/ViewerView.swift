import AVFoundation
import SwiftUI

/// 5.9 Viewer — "the frame opens" + missing-weekend strip, gestures from 5.
struct ViewerView: View {
    @State private var model: ViewerModel
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var dragOffset: CGFloat = 0
    /// A mostly-vertical drag is under way: paging is held still so a swipe up
    /// or down can't slide to the neighboring photo on the way.
    @State private var verticalLock = false
    @State private var frameOpen: CGFloat = 1
    @State private var initialID: String?
    @State private var livePlaying = false
    /// The motion's once-muted play on landing, while it runs.
    @State private var liveArrivalPlaying = false
    /// The Viewer's Live playback setting (see `LivePlaybackPreference`), on by default.
    @AppStorage(LivePlaybackPreference.key) private var livePlayback = true
    @State private var share = ShareFlow()
    @State private var confirmDelete = false
    /// Looking for the photo's copy in Apple Photos before deleting.
    @State private var findingLocalCopy = false
    @State private var showStack = false
    @State private var stackOverride: [String: Asset] = [:]
    @State private var showInspector = true
    @State private var closing = false
    /// The photo sphere open in the 360° view, if any.
    @State private var sphere: Asset?
    /// Height of the bottom bar, measured.
    @State private var bottomChrome: CGFloat = 82
    /// Fractional page position, read only by the backdrop so swipes blend its tint.
    @State private var progress = PageProgress()
    /// "Fri → Mon · 3 days", shown briefly in the date capsule after crossing a gap.
    @State private var gapNote: String?
    @State private var gapNoteTask: Task<Void, Never>?
    /// 0 = the photo, 1 = its back (iPhone details: the photo turned over).
    @State private var flip: Double = 0
    @State private var backShown = false
    /// Silver wave over a photo being favorited (0 → 1) or unfavorited (1 → 0).
    @State private var silver: Double = 0
    @State private var silverShown = false

    /// The recording opened to be heard, and where to start. Gone once it's left or zoomed.
    @State private var sound: (id: String, start: TimeInterval)?
    private let opensWithSound: Bool
    private let onSoundEnd: (() -> Void)?

    /// Top of the photo frame: below the top bar.
    private static let frameTop: CGFloat = 54 + 44 + 14

    init(request: ViewerRequest, session: Session) {
        _model = State(initialValue: ViewerModel(request: request, session: session))
        opensWithSound = request.soundStart != nil
        onSoundEnd = request.onSoundEnd
        _sound = State(initialValue: request.soundStart.map { (request.assets[request.index].id, $0) })
    }

    private var isPad: Bool { hSize == .regular }

    /// iPhone with controls showing: the photo sits in a rounded frame between them.
    /// Tapping (controls hidden) or zooming lets it fill the screen.
    private var framed: Bool { !isPad && model.chromeVisible && !model.zoomed }

    /// Where the photo frame may sit, or nil for full screen. Videos leave room for their controls.
    private func frameRegion(size: CGSize, video: Bool) -> CGRect? {
        guard framed else { return nil }
        let top = Self.frameTop, bottom = bottomChrome + 12 + (video ? 60 : 0)
        return CGRect(x: 12, y: top, width: max(1, size.width - 24), height: max(1, size.height - top - bottom))
    }

    /// The on-screen rectangle of an asset's image.
    private func mediaRect(_ a: Asset, size: CGSize) -> CGRect {
        if let r = frameRegion(size: size, video: a.isVideo) {
            return Self.fittedRect(ratio: a.ratio, in: r.size).offsetBy(dx: r.minX, dy: r.minY)
        }
        return Self.fittedRect(ratio: a.ratio, in: size)
    }

    var body: some View {
        @Bindable var model = model
        GeometryReader { geo in
            ZStack {
                ViewerBackdrop(assets: model.assets, progress: progress, dimmed: model.zoomed)
                pager(size: geo.size)
                    .mask { frameMask(size: geo.size) }
                    .opacity(backShown ? 0 : 1)
                    .allowsHitTesting(!backShown)
                if let a = model.current, framed, !backShown {
                    // Always present, so a new wave animates from its start
                    // instead of appearing at its end state.
                    SilverBloom(progress: silver, rect: mediaRect(a, size: geo.size), flat: reduceMotion)
                        .opacity(silverShown ? 1 : 0)
                }
                if backShown, let a = model.current {
                    photoCard(a, size: geo.size)
                    let r = backRect(a, size: geo.size)
                    BackSwipeCatcher { dy in
                        if !reduceMotion { flip = max(0, 1 - Double(max(0, dy)) / 420) }
                    } onEnd: { dy, vy in
                        if dy > 80 || vy > 700 {
                            turnBack()
                        } else {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { flip = 1 }
                        }
                    }
                    .frame(width: r.width, height: r.height)
                    .position(x: r.midX, y: r.midY)
                    .allowsHitTesting(false)
                }
                faceTagOverlay(size: geo.size)
                if model.chromeVisible && dragOffset == 0 {
                    chrome(size: geo.size).transition(.opacity)
                }
                if let s = sphere {
                    PhotoSphereView(asset: s) { withAnimation(Motion.fade) { sphere = nil } }
                        .transition(.opacity)
                        .zIndex(10)
                }
            }
            .offset(y: max(0, dragOffset))
            .scaleEffect(1 - min(0.18, max(0, dragOffset) / 1400))
            .background(Color.black.opacity(1 - min(0.7, Double(max(0, dragOffset)) / 500)).ignoresSafeArea())
            .simultaneousGesture(verticalDrag, isEnabled: !model.zoomed && sphere == nil)
        }
        .ignoresSafeArea()
        .statusBarHidden(!model.chromeVisible || sphere != nil)
        .persistentSystemOverlays(model.chromeVisible ? .automatic : .hidden)
        .interactiveDismissDisabled()
        .animation(Motion.fade, value: model.chromeVisible)
        .inspector(isPresented: Binding(get: { isPad && showInspector }, set: { showInspector = $0 })) {
            if let a = model.current {
                AssetDetailsView(asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? []) { router.openPeople($0) }
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 380)
                    .background(Tokens.ground.opacity(0.6))
            }
        }
        .sheet(isPresented: $confirmDelete) {
            DeleteConfirmSheet(count: 1) {
                if let id = model.currentID { delete(id, force: false) }
            } onPermanent: {
                if let id = model.currentID { delete(id, force: true) }
            }
        }
        .shareFlow(share)
        .task(id: model.currentID) {
            livePlaying = false
            liveArrivalPlaying = false
            model.faceTag = nil
            await model.onCurrentChanged()
        }
        .onChange(of: model.currentID) { old, new in
            noteGap(from: old, to: new)
            if new != sound?.id { sound = nil }
        }
        .onChange(of: livePlayback) { sound = nil }
        .onDisappear {
            guard opensWithSound else { return }
            // After the page's player has stopped, let other audio pick up again.
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                onSoundEnd?()
            }
        }
        .onAppear {
            progress.value = Double(model.index)
            startFrameOpen()
        }
        .onKeyPress(.leftArrow) { model.go(-1); return .handled }
        .onKeyPress(.rightArrow) { model.go(1); return .handled }
        .onKeyPress(.escape) {
            if sphere != nil { withAnimation(Motion.fade) { sphere = nil } } else { close() }
            return .handled
        }
        .background {
            Group {
                Button("Close") { close() }.keyboardShortcut(.cancelAction)
                Button("Move to Trash") { trashTapped() }.keyboardShortcut(.delete, modifiers: [])
            }
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    // MARK: Pager

    private func pager(size: CGSize) -> some View {
        @Bindable var model = model
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(model.assets) { a in
                    page(stackOverride[a.id] ?? a, isCurrent: a.id == model.currentID, size: size)
                        .frame(width: size.width, height: size.height)
                        .id(a.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $model.currentID)
        .scrollDisabled(model.zoomed || verticalLock)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Double.self) { g in
            Double(g.contentOffset.x / max(1, g.containerSize.width))
        } action: { _, p in
            progress.value = p
        }
        .animation(reduceMotion ? Motion.fade : Motion.snappy, value: framed)
        .onChange(of: model.currentID) { Haptics.tick() }
    }

    @ViewBuilder
    private func page(_ a: Asset, isCurrent: Bool, size: CGSize) -> some View {
        let framing = FramedMedia(ratio: a.ratio, size: size, region: frameRegion(size: size, video: a.isVideo))
        if a.isVideo {
            VideoPage(asset: a, isCurrent: isCurrent, showControls: model.chromeVisible, framing: framing,
                      controlsBottom: isPad ? 210 : bottomChrome + 10,
                      soundStart: sound?.id == a.id ? sound?.start : nil)
                .contentShape(Rectangle())
                .onTapGesture { model.chromeVisible.toggle() }
        } else {
            PhotoPage(asset: a, isCurrent: isCurrent, livePlaying: isCurrent ? $livePlaying : .constant(false),
                      livePlaysOnArrival: isCurrent && !model.zoomed
                          && (sound?.id == a.id
                              || LivePlaybackPreference.shouldAutoPlay(enabled: livePlayback, reduceMotion: reduceMotion,
                                                                       isLivePhoto: a.isLivePhoto)),
                      liveSoundOnArrival: sound?.id == a.id,
                      liveArrivalPlaying: isCurrent ? $liveArrivalPlaying : .constant(false)) { zoom in
                // Safety net: any zoom past rest counts, even if no start was reported.
                guard isCurrent, zoom > 1.02, !model.zoomed else { return }
                setZoomed(true)
            } onZoomActive: { active in
                // Only the page on screen may lock paging.
                guard isCurrent else { return }
                setZoomed(active)
            } onTap: {
                if a.isPhotoSphere { withAnimation(Motion.fade) { sphere = a } } else { model.chromeVisible.toggle() }
            } onLongPress: { unit, began in
                handleLongPress(a, unit: unit, began: began, size: size)
            }
            .modifier(framing)
        }
    }

    // MARK: "The frame opens"

    /// Face-source openings start masked tight on the face and open to the
    /// full photo; the photo itself never moves, so the face stays still.
    private func frameMask(size: CGSize) -> some View {
        let full = CGRect(origin: .zero, size: size)
        var rect = full
        var radius: CGFloat = 0
        if case .face(_, let unit) = model.source, model.currentID == initialID, frameOpen < 1, let a = model.current {
            let fit = Self.fittedRect(ratio: a.ratio, in: size)
            let side = max(unit.width * fit.width, unit.height * fit.height) * 1.5
            let cx = fit.minX + unit.midX * fit.width, cy = fit.minY + unit.midY * fit.height
            let face = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
            rect = face.interpolated(to: full, t: frameOpen)
            radius = (side / 2) * (1 - frameOpen)
        }
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }

    static func fittedRect(ratio: Double, in size: CGSize) -> CGRect {
        let r = CGFloat(max(0.05, ratio))
        var w = size.width, h = w / r
        if h > size.height { h = size.height; w = h * r }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func startFrameOpen() {
        initialID = model.currentID
        guard case .face = model.source else { return }
        frameOpen = 0
        model.chromeVisible = false
        withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.75, dampingFraction: 0.86).delay(0.12)) { frameOpen = 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(Motion.fade) { model.chromeVisible = true }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        if case .face = model.source, model.currentID == initialID, !reduceMotion {
            // Closes back to the crop.
            model.chromeVisible = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { frameOpen = 0; dragOffset = 0 }
            Task {
                try? await Task.sleep(for: .milliseconds(380))
                dismiss()
            }
        } else {
            dismiss()
        }
    }

    // MARK: Vertical gestures — down closes, up turns the photo over.
    // With the back showing, dragging down turns it back, following the finger.

    private var verticalDrag: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) * 1.3 else { return }
                if !verticalLock { verticalLock = true }
                if backShown { return }   // BackSwipeCatcher turns the back over.
                if v.translation.height > 0 { dragOffset = v.translation.height }
            }
            .onEnded { v in
                let dy = v.translation.height, dx = v.translation.width
                verticalLock = false
                if backShown { return }
                defer { if !closing { withAnimation(Motion.spring) { dragOffset = 0 } } }
                guard abs(dy) > abs(dx) * 1.15 else { return }
                if dy > 120 || v.predictedEndTranslation.height > 300 {
                    close()
                } else if abs(dx) < 50, dy < -45 || v.predictedEndTranslation.height < -160 {
                    if isPad { showInspector = true } else { openDetails() }
                }
            }
    }

    // MARK: Long-press a face → "Maya over time →"

    private func handleLongPress(_ a: Asset, unit: CGPoint, began: Bool, size: CGSize) {
        if began, let face = model.face(at: unit, assetID: a.id), let p = face.person {
            let fit = mediaRect(a, size: size)
            let pt = CGPoint(x: fit.minX + face.unitRect.midX * fit.width, y: fit.minY + face.unitRect.minY * fit.height)
            Haptics.tap()
            withAnimation(Motion.spring) { model.faceTag = (p.id, p.name.isEmpty ? "This person" : p.name, pt) }
            return
        }
        if a.isLivePhoto { livePlaying = began }
    }

    @ViewBuilder private func faceTagOverlay(size: CGSize) -> some View {
        if let tag = model.faceTag {
            Button {
                router.openPeople(tag.personId)
            } label: {
                HStack(spacing: 6) {
                    Text("\(tag.name) over time").font(.subheadline.weight(.bold))
                    Image(systemName: "arrow.right").font(.caption.weight(.heavy))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(Capsule().fill(session.ambient.accent))
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .position(x: min(max(110, tag.point.x), size.width - 110), y: max(80, tag.point.y - 30))
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .onTapGesture {}
        }
    }

    // MARK: Chrome

    @ViewBuilder
    private func chrome(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if let a = model.current { bottomBar(a) }
            }
            .padding(.top, 54)
            if !backShown { badges(size: size) }
        }
    }

    /// One 52 pt glass capsule: Favorite · filmstrip · Share · Trash. Trash sits
    /// at the far right, under the thumb, because it's used often.
    private func bottomBar(_ a: Asset) -> some View {
        let fav = session.actions.isFavorite(a)
        return HStack(spacing: 0) {
            barButton(fav ? "heart.fill" : "heart", fav ? "Unfavorite" : "Favorite",
                      tint: fav ? Color(hex: 0xFF6482) : .white) {
                toggleFavorite(a)
            }
            .symbolEffect(.bounce, value: fav)
            MissingWeekendStrip(assets: model.assets, currentIndex: model.index) { i in
                if let id = model.assets[safe: i]?.id { model.select(id) }
            }
            barButton("square.and.arrow.up", "Share") { share.share([a.id], client: session.client) }
            barButton("trash", "Delete", tint: Color(hex: 0xFF8A80)) { trashTapped() }
                .opacity(findingLocalCopy ? 0.5 : 1)
        }
        .padding(.horizontal, 4)
        .frame(height: 52)
        .glassCapsule(fill: 0.12)
        .frame(maxWidth: isPad ? 560 : .infinity)
        .padding(.horizontal, 12)
        .padding(.bottom, isPad ? 34 : 30)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChrome = $0 }
    }

    private func barButton(_ icon: String, _ label: String, tint: Color = .white, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: The photo's other side

    /// The photo turning over, like a print: the back is exactly the photo's
    /// size. Its content is laid out at least 340 × 480 pt and scaled down to
    /// fit, so a small landscape print still holds everything.
    /// The back is the photo's size, but at least 300 × 420 pt (within the frame
    /// region), so a panorama's thin strip grows into a readable card as it turns.
    private func backRect(_ a: Asset, size: CGSize) -> CGRect {
        let photo = mediaRect(a, size: size)
        let region = frameRegion(size: size, video: a.isVideo) ?? CGRect(origin: .zero, size: size)
        let w = min(region.width, max(photo.width, 300)), h = min(region.height, max(photo.height, 420))
        let x = min(max(region.minX, photo.midX - w / 2), region.maxX - w)
        let y = min(max(region.minY, photo.midY - h / 2), region.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func photoCard(_ a: Asset, size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let photo = mediaRect(a, size: size)
        let rect = backRect(a, size: size)
        let s = max(1, 340 / max(1, rect.width), 480 / max(1, rect.height))
        return FlipCard(progress: flip, from: photo, to: rect, flat: reduceMotion) {
            AssetImage(id: a.id, thumbhash: a.thumbhash, size: .preview)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        } back: {
            PhotoBack(asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? [], ink: session.ambient.accent,
                      cornerRadius: 26 * s) {
                router.openPeople($0)
            } onTurnOver: {
                turnBack()
            }
            .frame(width: rect.width * s, height: rect.height * s)
            .scaleEffect(1 / s)
            .frame(width: rect.width, height: rect.height)
        }
    }

    /// iPhone: turn the photo over (controls come back first if hidden). iPad: inspector.
    private func openDetails() {
        if isPad { showInspector.toggle(); return }
        guard !backShown else { turnBack(); return }
        guard !model.zoomed, model.current != nil else { return }
        let wait = !model.chromeVisible
        model.chromeVisible = true
        Task {
            if wait { try? await Task.sleep(for: .milliseconds(300)) }
            flip = 0
            backShown = true
            Haptics.tap()
            // Next turn of the run loop, so the card is on screen before it turns.
            DispatchQueue.main.async {
                withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.6, dampingFraction: 0.84)) { flip = 1 }
            }
        }
    }

    private func turnBack() {
        Haptics.tap()
        withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.6, dampingFraction: 0.84)) {
            flip = 0
        } completion: {
            if flip == 0 { backShown = false }
        }
    }

    // MARK: Silvering

    /// Favoriting silvers the photo from the corner nearest the heart;
    /// unfavoriting draws the silver back into it.
    private func toggleFavorite(_ a: Asset) {
        let willFavorite = !session.actions.isFavorite(a)
        Task { await session.actions.toggleFavorite(a) }
        guard framed, !backShown else { return }
        if willFavorite { Haptics.success() }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            silver = willFavorite ? 0 : 1
            silverShown = true
        }
        // Next turn of the run loop, so the wave starts from its first frame.
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: reduceMotion ? 0.5 : 1.2)) {
                silver = willFavorite ? 1 : 0
            } completion: {
                silverShown = false
            }
        }
    }

    // MARK: Zoom

    /// Zooming takes the whole screen from the first moment of a pinch or
    /// double-tap: the frame and controls give way, the glow fades to black.
    private func setZoomed(_ z: Bool) {
        guard model.zoomed != z else { return }
        model.zoomed = z
        if z {
            model.chromeVisible = false
            sound = nil
        }
    }

    // MARK: Gap callout

    /// When the current photo moves across a capture gap (> 6 h), the date
    /// capsule briefly reads "Fri → Mon · 3 days".
    private func noteGap(from old: String?, to new: String?) {
        let assets = model.assets
        guard let old, let new, let i = assets.firstIndex(where: { $0.id == old }),
              let j = assets.firstIndex(where: { $0.id == new }), i != j else { return }
        let lo = min(i, j), hi = max(i, j)
        guard hi - lo <= 400 else { return }
        let crossed = (lo..<hi).contains { k in
            GapBands.width(gapHours: abs(assets[k + 1].localDate.timeIntervalSince(assets[k].localDate)) / 3600) > 0
        }
        guard crossed else { return }
        let label = GapBands.label(from: assets[i].localDate, to: assets[j].localDate)
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { gapNote = label }
        AccessibilityNotification.Announcement(
            label.replacingOccurrences(of: " → ", with: " to ").replacingOccurrences(of: " · ", with: ", ")
        ).post()
        gapNoteTask?.cancel()
        gapNoteTask = Task {
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? Motion.fade : Motion.spring) { gapNote = nil }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(systemName: "chevron.down", label: "Close") { close() }
            Spacer()
            if let a = model.current { dateCapsule(a) }
            Spacer()
            moreMenu
        }
        .padding(.horizontal, 12)
    }

    /// Date and place; tapping turns the photo over to its back (iPad: inspector).
    /// After crossing a gap, the date line briefly shows the gap instead.
    private func dateCapsule(_ a: Asset) -> some View {
        Button {
            openDetails()
        } label: {
            HStack(spacing: 8) {
                VStack(spacing: 0) {
                    Group {
                        if let gapNote {
                            Text(gapNote).foregroundStyle(session.ambient.accent)
                        } else {
                            Text(dateTitle(a))
                        }
                    }
                    .font(.subheadline.weight(.bold)).tabular()
                    .id(gapNote ?? "date")
                    .transition(.blurReplace)
                    Text([AssetText.place(a, model.currentDetail).map { $0.components(separatedBy: ",").first ?? $0 }, typeLabel(a)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                }
                Image(systemName: "info.circle")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 12)
            .frame(minHeight: 44)
            .glassCapsule(fill: 0.12)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(backShown ? "Turns the photo back over" : "Turns the photo over for place, people and camera details")
    }

    /// "Today, 15:12", "Yesterday, 09:30", "Thu, Dec 10, 18:42", "Jul 4, 2025, 21:05".
    private func dateTitle(_ a: Asset) -> String {
        let todayLocal = LocalClock.local(fromUTC: Date(), offsetHours: a.localOffsetHours)
        let days = LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(a.localDate), to: LocalClock.startOfDay(todayLocal)).day ?? 0
        let day: String
        switch days {
        case 0: day = "Today"
        case 1: day = "Yesterday"
        case 2..<7: day = LocalClock.string(a.localDate, .weekdayDayMonth)
        default:
            day = LocalClock.year(a.localDate) == LocalClock.year(todayLocal)
                ? LocalClock.string(a.localDate, .dayMonth) : LocalClock.string(a.localDate, .dayMonthYear)
        }
        return "\(day), \(LocalClock.clock(a.localDate))"
    }

    private func typeLabel(_ a: Asset) -> String {
        let live = model.currentDetail?.livePhotoVideoId != nil || a.isLivePhoto
        if a.isVideo { return "Video" }
        if live { return "Live Photo" }
        return a.typeLabel
    }

    private var moreMenu: some View {
        Menu {
            if let a = model.current {
                Button { toggleFavorite(a) } label: {
                    Label(session.actions.isFavorite(a) ? "Unfavorite" : "Favorite", systemImage: session.actions.isFavorite(a) ? "heart.slash" : "heart")
                }
                Button { share.share([a.id], client: session.client) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                Button { share.share([a.id], client: session.client) } label: { Label("Download original", systemImage: "arrow.down.circle") }
                Button { openDetails() } label: { Label("Info", systemImage: "info.circle") }
                Button {
                    router.revealInAllPhotosAfterViewer(stackOverride[a.id] ?? a)
                    close()
                } label: {
                    Label("Show in All photos", systemImage: "photo.on.rectangle")
                }
                Divider()
                Button(role: .destructive) { trashTapped() } label: { Label("Delete", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).glassCircle(fill: 0.12)
        }
        .accessibilityLabel("More")
    }

    /// Small badges on the photo's top-left corner: Live, RAW, Panorama, stack.
    @ViewBuilder private func badges(size: CGSize) -> some View {
        if let a = model.current {
            let r = mediaRect(a, size: size)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if a.isLivePhoto {
                        Button {
                            Haptics.tap()
                            livePlayback.toggle()
                        } label: {
                            MediaBadge {
                                Image(systemName: livePlaying || liveArrivalPlaying ? "livephoto.play"
                                                  : livePlayback ? "livephoto" : "livephoto.slash")
                                    .contentTransition(.symbolEffect(.replace))
                                Text("LIVE")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Live playback")
                        .accessibilityValue(livePlayback ? "on" : "off")
                        .accessibilityHint("Turns playing Live Photos on arrival on or off. Touch and hold the photo to play with sound.")
                    }
                    if model.currentDetail.map({ Asset(dto: $0).isRaw }) ?? a.isRaw {
                        MediaBadge { Text("RAW") }
                    }
                    if a.isPhotoSphere {
                        Button { withAnimation(Motion.fade) { sphere = a } } label: {
                            MediaBadge { Image(systemName: "rotate.3d"); Text("360°") }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo sphere")
                        .accessibilityHint("Opens the 360° view")
                    } else if a.isPanorama {
                        MediaBadge { Image(systemName: "pano"); Text("PANO") }.accessibilityLabel("Panorama")
                    }
                    if let n = a.stackCount, n > 1 {
                        Button { showStack.toggle(); Task { await model.loadStack(a) } } label: {
                            MediaBadge {
                                Image(systemName: "square.stack.3d.up.fill")
                                Text("\(stackPosition(a)) of \(n)")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(DragGesture(minimumDistance: 10).onEnded { v in
                            if v.translation.height < -10 { showStack = true; Task { await model.loadStack(a) } }
                        })
                        .accessibilityLabel("Stack, \(stackPosition(a)) of \(n)")
                        .accessibilityHint("Browse the stack")
                    }
                }
                .frame(minHeight: 44)
                if showStack, let sid = a.stackId, let items = model.stackAssets[sid] {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(items) { s in
                                AssetTile(asset: s, size: 54, radius: 10, showBadges: false)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: (stackOverride[a.id]?.id ?? a.id) == s.id ? 2 : 0))
                                    .onTapGesture { stackOverride[a.id] = s.id == a.id ? nil : s }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: max(80, min(r.width, size.width - 24) - 20), alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .glass(cornerRadius: 18, fill: 0.10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.leading, max(12, r.minX + 10))
            .padding(.top, max(r.minY, Self.frameTop - 6))
        }
    }

    private func stackPosition(_ a: Asset) -> Int {
        guard let sid = a.stackId, let items = model.stackAssets[sid] else { return 1 }
        let shown = stackOverride[a.id]?.id ?? a.id
        return (items.firstIndex { $0.id == shown } ?? 0) + 1
    }

    // MARK: Delete

    /// Trash: if the photo is also in this iPhone's Apple Photos, iOS's own
    /// delete prompt is the only confirmation and it goes to the Immich Trash;
    /// otherwise our Trash / Delete permanently sheet appears.
    private func trashTapped() {
        guard let a = model.current, !findingLocalCopy else { return }
        findingLocalCopy = true
        Haptics.tap()
        let known = model.details[a.id].map { [a.id: $0] } ?? [:]
        Task {
            let result = await session.actions.deleteLocalCopies([a.id], known: known)
            findingLocalCopy = false
            switch result {
            case .noLocalCopies: confirmDelete = true
            case .declined: break
            case .deleted(let n): delete(a.id, force: false, onPhone: n)
            }
        }
    }

    private func delete(_ id: String, force: Bool, onPhone: Int = 0) {
        guard model.remove(id) else { return }
        Task {
            if force { await session.actions.deletePermanently([id]) } else { await session.actions.moveToTrash([id], onPhone: onPhone) }
        }
        if model.assets.isEmpty { dismiss() }
    }
}

/// Photo page: preview (progressive from thumbnail) → full size when zoomed.
struct PhotoPage: View {
    let asset: Asset
    let isCurrent: Bool
    @Binding var livePlaying: Bool
    /// Play the Live Photo's motion once, muted, now (the Viewer's Live playback setting, on the current page).
    var livePlaysOnArrival = false
    var liveSoundOnArrival = false
    var liveArrivalPlaying: Binding<Bool> = .constant(false)
    var onZoom: (CGFloat) -> Void
    var onZoomActive: (Bool) -> Void
    var onTap: () -> Void
    var onLongPress: (CGPoint, Bool) -> Void

    @Environment(Session.self) private var session
    @State private var image: UIImage?
    @State private var wantsFull = false

    var body: some View {
        ZStack {
            if let image {
                ZoomableImage(image: image, onZoom: { z in
                    onZoom(z)
                    if z > 1.3, !wantsFull { wantsFull = true }
                }, onZoomActive: onZoomActive, onLongPress: onLongPress, onTap: onTap)
            } else {
                AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .thumbnail, contentMode: .fit)
                    .onTapGesture(perform: onTap)
            }
            if let vid = asset.livePhotoVideoId {
                LivePhotoOverlay(videoId: vid, playing: $livePlaying, playsOnArrival: livePlaysOnArrival,
                                 soundOnArrival: liveSoundOnArrival,
                                 arrivalPlaying: liveArrivalPlaying)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(asset.accessibilityLabel)
        .accessibilityAddTraits(.isImage)
        .task(id: asset.id) {
            let p = session.pipeline
            if let hit = p.cached(asset.id, .fullsize) ?? p.cached(asset.id, .preview) {
                image = hit
            } else {
                if let t = p.cached(asset.id, .thumbnail) { image = t }
                if let pv = try? await p.image(asset.id, .preview) { image = pv }
            }
        }
        .task(id: wantsFull) {
            guard wantsFull, let full = try? await session.pipeline.image(asset.id, .fullsize) else { return }
            image = full
        }
    }
}

/// Fits full-screen media into a rounded frame inside `region` (nil = full screen,
/// no frame). It scales the full-screen view instead of resizing it, so the zoom
/// view keeps its layout and the change animates.
struct FramedMedia: ViewModifier {
    let ratio: Double
    let size: CGSize
    let region: CGRect?

    func body(content: Content) -> some View {
        let full = ViewerView.fittedRect(ratio: ratio, in: size)
        let target = region.map { ViewerView.fittedRect(ratio: ratio, in: $0.size).offsetBy(dx: $0.minX, dy: $0.minY) } ?? full
        let s = full.width > 0 ? max(0.05, target.width / full.width) : 1
        let on = region != nil
        let shape = RoundedRectangle(cornerRadius: on ? 26 / s : 0, style: .continuous)
        // Framed: clip to the photo. Full screen: clip to the screen, so a zoomed
        // photo can grow into the space above and below it.
        let clip = on ? full : CGRect(origin: .zero, size: size)
        content
            .frame(width: size.width, height: size.height)
            .mask { shape.frame(width: clip.width, height: clip.height).position(x: clip.midX, y: clip.midY) }
            .overlay {
                shape.strokeBorder(Color.white.opacity(on ? 0.2 : 0), lineWidth: 1 / s)
                    .frame(width: full.width, height: full.height).position(x: full.midX, y: full.midY)
                    .allowsHitTesting(false)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(on ? 0.5 : 0), radius: 30, y: 18)
            .scaleEffect(s)
            .offset(x: target.midX - full.midX, y: target.midY - full.midY)
    }
}

/// A small dark capsule on the photo's corner.
struct MediaBadge<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 4) { content }
            .font(.caption2.weight(.heavy))
            .tracking(0.6)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
    }
}

extension CGRect {
    func interpolated(to o: CGRect, t: CGFloat) -> CGRect {
        CGRect(x: minX + (o.minX - minX) * t, y: minY + (o.minY - minY) * t,
               width: width + (o.width - width) * t, height: height + (o.height - height) * t)
    }
}

/// Fractional page position of the viewer's pager. A class so that only the
/// backdrop, which reads it, redraws while a swipe is in flight.
@Observable final class PageProgress {
    var value: Double = 0
}

/// Blurred, breathing copy of the photo behind the viewer. During a swipe the
/// outgoing and incoming photos' glows blend with the finger; while zoomed it
/// fades to black so the photo's detail holds attention. Grey photos
/// (screenshots, documents) would glow a dull grey, so drifting color blobs
/// from a curated palette show through behind them instead.
struct ViewerBackdrop: View {
    let assets: [Asset]
    let progress: PageProgress
    let dimmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = min(max(0, progress.value), Double(max(0, assets.count - 1)))
        let i = Int(p.rounded(.down)), f = p - Double(i)
        let layers = [(assets[safe: i], 1 - f), (assets[safe: i + 1], f)]
            .compactMap { a, w in a.map { ($0, w) } }
            .filter { $0.1 > 0.001 }
        let grey = layers.reduce(0.0) { $0 + Palette.greyness(thumbhash: $1.0.thumbhash) * $1.1 }
        ZStack {
            Color.black
            AmbientBackground(intensity: 1)
                .opacity(grey * (dimmed ? 0 : 1))
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                let breath = sin(t * 2 * .pi / 6)
                ZStack {
                    ForEach(layers, id: \.0.id) { a, w in
                        AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                            .scaleEffect(1.25 + 0.05 * breath)
                            .saturation(1.35)
                            .blur(radius: 50)
                            .opacity((0.55 + 0.1 * breath) * w * (1 - 0.75 * Palette.greyness(thumbhash: a.thumbhash)))
                    }
                }
            }
            .opacity(dimmed ? 0 : 1)
            Color.black.opacity(0.35)
        }
        .animation(.easeInOut(duration: 0.4), value: dimmed)
        .accessibilityHidden(true)
    }
}

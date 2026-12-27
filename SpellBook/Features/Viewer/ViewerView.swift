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
    @Environment(\.dynamicTypeSize) private var textSize

    @State private var dragOffset: CGFloat = 0
    /// A mostly-vertical drag is under way: paging is held still so a swipe up
    /// or down can't slide to the neighboring photo on the way.
    @State private var verticalLock = false
    @State private var livePlaying = false
    /// The motion's once-muted play on landing, while it runs.
    @State private var liveArrivalPlaying = false
    /// The Viewer's Live playback setting (see `LivePlaybackPreference`), on by default.
    @AppStorage(LivePlaybackPreference.key) private var livePlayback = true
    @State private var share = ShareFlow()
    @State private var saver = PhotoSaver()
    @State private var confirmDelete = false
    /// Looking for the photo's copy in Apple Photos before deleting.
    @State private var findingLocalCopy = false
    @State private var showStack = false
    @State private var showInspector = true
    @State private var closing = false
    /// The photo sphere open in the 360° view, if any.
    @State private var sphere: Asset?
    /// Height of the lines above the photo, measured. It depends only on the text size.
    @State private var headerHeight: CGFloat = 71
    /// The photo's place, for its flight to All photos.
    @State private var flightAnchor = PhotoFlightAnchor()
    /// Fractional page position, read only by the backdrop so swipes blend its tint.
    @State private var progress = PageProgress()
    /// "Fri → Mon · 3 days", shown briefly in the small line at the top after crossing a gap.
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
    private let request: ViewerRequest

    init(request: ViewerRequest, session: Session) {
        _model = State(initialValue: request.model ?? ViewerModel(request: request, session: session))
        self.request = request
        _sound = State(
            initialValue: request.soundStart.flatMap { start in
                request.photos[safe: request.index].map { ($0.id, start) }
            })
    }

    private var isPad: Bool { hSize == .regular }

    /// iPhone with controls showing: the photo sits in a rounded frame between them.
    /// Tapping (controls hidden) or zooming lets it fill the screen.
    private var framed: Bool { !isPad && model.chromeVisible && !model.zoomed }

    private var spellsOut: Bool { model.spells.isOut }

    /// Where the photo frame may sit, or nil for full screen. Videos leave room for their controls.
    private func frameRegion(_ room: ViewerRoom, video: Bool) -> CGRect? {
        guard framed else { return nil }
        return spellsOut ? spellsLayout(room).photo : room.photoRegion(video: video)
    }

    private func spellsLayout(_ room: ViewerRoom) -> PhotoSpellsLayout {
        PhotoSpellsLayout(room: room, largeText: textSize > .xxLarge)
    }

    /// The on-screen rectangle of an asset's image.
    private func mediaRect(_ a: Asset, room: ViewerRoom) -> CGRect {
        if let r = frameRegion(room, video: a.isVideo) {
            return Self.fittedRect(ratio: a.ratio, in: r.size).offsetBy(dx: r.minX, dy: r.minY)
        }
        return Self.fittedRect(ratio: a.ratio, in: room.size)
    }

    var body: some View {
        // The outer reader sees the safe area, the inner one the whole screen.
        GeometryReader { safe in
            GeometryReader { geo in
                screen(room: ViewerRoom(size: geo.size, insets: safe.safeAreaInsets, headerHeight: headerHeight))
            }
            .ignoresSafeArea()
        }
        .statusBarHidden(!model.chromeVisible || sphere != nil)
        .persistentSystemOverlays(model.chromeVisible ? .automatic : .hidden)
        .interactiveDismissDisabled()
        .animation(Motion.fade, value: model.chromeVisible)
        .inspector(isPresented: Binding(get: { isPad && showInspector }, set: { showInspector = $0 })) {
            if let a = model.current {
                AssetDetailsView(asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? []) {
                    router.openPeople($0)
                }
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
        .overlay(alignment: .bottom) { ToastView(isOverViewer: true).padding(.bottom, 96) }
        .task(id: model.currentID) {
            livePlaying = false
            liveArrivalPlaying = false
            model.faceTag = nil
            await model.onCurrentChanged()
        }
        .task(id: isPad) {
            guard !isPad, PhotoPageSpells.isOffered else { return }
            await session.photoSpells.pageIsOpen()
        }
        .task(id: isPad) {
            guard !isPad, PhotoPageSpells.isOffered else { return model.spells.putAway() }
            await model.followSpells()
        }
        .onChange(of: model.currentID) { old, new in
            noteGap(from: old, to: new)
            if new != sound?.id { sound = nil }
            if let photo = model.current { request.onPhoto?(photo) }
        }
        .onChange(of: livePlayback) { sound = nil }
        .onDisappear {
            guard request.soundStart != nil else { return }
            // After the page's player has stopped, let other audio pick up again.
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                request.onSoundEnd?()
            }
        }
        .onAppear {
            progress.value = Double(model.index)
            router.fanFlight?.arrive(at: flightAnchor)
        }
        .onKeyPress(.leftArrow) {
            model.go(-1); return .handled
        }
        .onKeyPress(.rightArrow) {
            model.go(1); return .handled
        }
        .onKeyPress(.escape) {
            if sphere != nil {
                withAnimation(Motion.fade) { sphere = nil }
            } else if spellsOut {
                putSpellsAway()
            } else {
                close()
            }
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

    private func screen(room: ViewerRoom) -> some View {
        ZStack {
            // It stays when the page is pulled down, or its edges would show.
            ViewerBackdrop(photos: model.photos, progress: progress, dimmed: model.zoomed)
            content(room: room)
                .offset(y: max(0, dragOffset))
                .scaleEffect(1 - min(0.18, max(0, dragOffset) / 1400))
        }
        .simultaneousGesture(verticalDrag(room: room), isEnabled: !model.zoomed && sphere == nil)
    }

    private func content(room: ViewerRoom) -> some View {
        ZStack {
            let _ = describeFlight(room)
            pager(room: room)
                .opacity(backShown || router.fanPhotoAway ? 0 : 1)
                .allowsHitTesting(!backShown)
            if let a = model.current, framed, !backShown {
                // Always present, so a new wave animates from its start
                // instead of appearing at its end state.
                SilverBloom(progress: silver, rect: mediaRect(a, room: room), flat: reduceMotion)
                    .opacity(silverShown ? 1 : 0)
            }
            if backShown, let a = model.current {
                photoCard(a, room: room).opacity(router.fanPhotoAway ? 0 : 1)
                let r = backRect(a, room: room)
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
            PhotoFlightAnchorView(anchor: flightAnchor).allowsHitTesting(false).accessibilityHidden(true)
            faceTagOverlay(room: room)
            if model.chromeVisible && dragOffset == 0 {
                chrome(room: room).transition(.opacity)
            }
            if spellsOut { spells(room: room) }
            if let s = sphere {
                PhotoSphereView(asset: s) { withAnimation(Motion.fade) { sphere = nil } }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
    }

    // MARK: Pager

    /// Every page keeps its own place, its position times the width. Empty space stands in for the photos outside the
    /// window, so moving the window moves nothing on screen.
    private func pager(room: ViewerRoom) -> some View {
        @Bindable var model = model
        let window = model.pages.window
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(model.pages.nearby) { a in
                    page(
                        model.stackOverride[a.id] ?? model.described(a), isCurrent: a.id == model.currentID, room: room
                    )
                    .allowsHitTesting(!spellsOut)
                    .overlay {
                        // Inside the pager, so that swiping goes on. Zoom, faces and Live Photos wait.
                        if spellsOut {
                            Color.clear.contentShape(Rectangle()).onTapGesture { putSpellsAway() }.accessibilityHidden(
                                true)
                        }
                    }
                    .frame(width: room.size.width, height: room.size.height)
                    .id(a.id)
                }
            }
            .scrollTargetLayout()
            .padding(.leading, CGFloat(window.lowerBound) * room.size.width)
            .padding(.trailing, CGFloat(model.photos.count - window.upperBound) * room.size.width)
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: model.pagerNeedsPlacing ? .constant(nil) : $model.currentID)
        .onChange(of: model.pagerNeedsPlacing, initial: true) { model.pagerNeedsPlacing = false }
        .onChange(of: room.size.width) { model.placePager() }
        .onScrollPhaseChange { _, phase in model.pagerIsMoving = phase != .idle }
        .scrollDisabled(model.zoomed || verticalLock)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Double.self) { g in
            Double(g.contentOffset.x / max(1, g.containerSize.width))
        } action: { _, p in
            progress.value = p
        }
        .animation(reduceMotion ? Motion.fade : Motion.snappy, value: framed)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: spellsOut)
        .onChange(of: model.currentID) { Haptics.tick() }
    }

    @ViewBuilder
    private func page(_ a: Asset, isCurrent: Bool, room: ViewerRoom) -> some View {
        let framing = FramedMedia(ratio: a.ratio, size: room.size, region: frameRegion(room, video: a.isVideo))
        if a.isVideo {
            VideoPage(
                asset: a, isCurrent: isCurrent, showControls: model.chromeVisible && !spellsOut, framing: framing,
                controlsBottom: isPad ? 210 : room.bottomControls + 10,
                soundStart: sound?.id == a.id ? sound?.start : nil, rests: spellsOut
            )
            .contentShape(Rectangle())
            .onTapGesture { model.chromeVisible.toggle() }
        } else {
            PhotoPage(
                asset: a, isCurrent: isCurrent, livePlaying: isCurrent ? $livePlaying : .constant(false),
                livePlaysOnArrival: isCurrent && !model.zoomed && !spellsOut
                    && (sound?.id == a.id
                        || LivePlaybackPreference.shouldAutoPlay(
                            enabled: livePlayback, reduceMotion: reduceMotion,
                            isLivePhoto: a.isLivePhoto)),
                liveSoundOnArrival: sound?.id == a.id,
                liveArrivalPlaying: isCurrent ? $liveArrivalPlaying : .constant(false)
            ) { zoom in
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
                handleLongPress(a, unit: unit, began: began, room: room)
            }
            .modifier(framing)
        }
    }

    static func fittedRect(ratio: Double, in size: CGSize) -> CGRect {
        let r = CGFloat(max(0.05, ratio))
        var w = size.width, h = w / r
        if h > size.height { h = size.height; w = h * r }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// Where the photo is, for its flight from Home's fan and back.
    private func describeFlight(_ room: ViewerRoom) {
        guard request.flies else { return }
        let photo = model.current, rect = photo.map { mediaRect($0, room: room) } ?? .zero
        flightAnchor.cornerRadius = framed ? ViewerRoom.photoRadius : 0
        flightAnchor.refresh = { [weak flightAnchor, pipeline = session.pipeline] in
            guard let flightAnchor else { return }
            guard let photo, let image = pipeline.bestCached(photo.id) else { return flightAnchor.pose = nil }
            flightAnchor.pose = PhotoFlightPose(assetID: photo.id, image: image, frame: rect, opening: rect)
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        if request.flies, FanFlight.close(from: flightAnchor, router: router) { return }
        dismiss()
    }

    // MARK: Vertical gestures — down closes, up turns the photo over.
    // With the back showing, dragging down turns it back, following the finger.

    private func verticalDrag(room: ViewerRoom) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) * 1.3 else { return }
                if !verticalLock { verticalLock = true }
                if backShown || spellsOut { return }  // BackSwipeCatcher turns the back over.
                if v.translation.height > 0 { dragOffset = v.translation.height }
            }
            .onEnded { v in
                let dy = v.translation.height, dx = v.translation.width
                verticalLock = false
                if backShown { return }
                defer { if !closing { withAnimation(Motion.spring) { dragOffset = 0 } } }
                guard abs(dy) > abs(dx) * 1.15 else { return }
                if spellsOut {
                    let layout = spellsLayout(room)
                    let scrollsList = layout.kind != .arc && layout.spells.contains(v.startLocation)
                    if dy > 60, !scrollsList { putSpellsAway() }
                    return
                }
                if dy > 120 || v.predictedEndTranslation.height > 300 {
                    close()
                } else if abs(dx) < 50, dy < -45 || v.predictedEndTranslation.height < -160 {
                    if isPad { showInspector = true } else { openDetails() }
                }
            }
    }

    // MARK: Long-press a face → "Maya over time →"

    private func handleLongPress(_ a: Asset, unit: CGPoint, began: Bool, room: ViewerRoom) {
        if began, let face = model.face(at: unit, assetID: a.id), let p = face.person {
            let fit = mediaRect(a, room: room)
            let pt = CGPoint(
                x: fit.minX + face.unitRect.midX * fit.width, y: fit.minY + face.unitRect.minY * fit.height)
            Haptics.tap()
            withAnimation(Motion.spring) { model.faceTag = (p.id, p.name.isEmpty ? "This person" : p.name, pt) }
            return
        }
        if a.isLivePhoto { livePlaying = began }
    }

    @ViewBuilder private func faceTagOverlay(room: ViewerRoom) -> some View {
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
            .position(x: min(max(110, tag.point.x), room.size.width - 110), y: max(80, tag.point.y - 30))
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .onTapGesture {}
        }
    }

    // MARK: Chrome

    private func chrome(room: ViewerRoom) -> some View {
        ZStack(alignment: .topLeading) {
            if isPad {
                VStack(spacing: 0) {
                    padTopBar
                    Spacer(minLength: 0)
                    if let a = model.current { padBottomBar(a) }
                }
                .padding(.top, 54)
            } else if let a = model.current {
                VStack(spacing: 0) {
                    header(a)
                    Spacer(minLength: 0)
                    bar(a, room: room)
                }
                .padding(room.insets)
                .debugFlight { flyToAllPhotos(a, room: room) }
            }
            if !backShown, !spellsOut {
                badges(room: room).transition(.opacity)
                if let a = model.current, a.isOnlyOnPhone { notUploadedBadge(a, room: room).transition(.opacity) }
            }
        }
    }

    private func header(_ a: Asset) -> some View {
        // In a stack, the photo picked from it.
        let shown = model.stackOverride[a.id] ?? a
        let now = LocalClock.local(fromUTC: Date(), offsetHours: a.localOffsetHours)
        let moreLikeThis: ((CGPoint) -> Void)? =
            session.features.smartSearch ? { openSimilar(shown, button: $0) } : nil
        return PhotoPageHeader(
            heading: PhotoHeading(date: a.localDate, now: now, place: AssetText.place(a, model.currentDetail)),
            gapNote: gapNote, accent: session.ambient.accent, hint: turnOverHint,
            turnOver: openDetails,
            share: {
                Haptics.tap()
                share.share([a.id], client: session.client)
            },
            download: {
                Haptics.tap()
                saver.save(model.described(shown), session: session)
            },
            isSaving: saver.saving.contains(shown.id), moreLikeThis: moreLikeThis, isUploaded: !a.isOnlyOnPhone,
            star: PhotoPageSpells.isOffered
                ? PhotoStar(spells: model.spells) { if spellsOut { putSpellsAway() } else { bringSpellsOut() } } : nil
        )
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            headerHeight = $0
        }
        .padding(.top, ViewerRoom.headerTop)
    }

    private func bar(_ a: Asset, room: ViewerRoom) -> some View {
        PhotoPageBar(
            back: request.underneath, isFavorite: session.actions.isFavorite(a), deleteIsWaiting: findingLocalCopy,
            isUploaded: !a.isOnlyOnPhone,
            close: close, favorite: { toggleFavorite(a) }, delete: trashTapped,
            openAllPhotos: request.isOverAllPhotos
                ? nil : { flyToAllPhotos(model.stackOverride[a.id] ?? a, room: room) }
        ) {
            filmstrip
        }
    }

    private var filmstrip: some View {
        MissingWeekendStrip(photos: model.photos, currentIndex: model.index) { model.select($0) }
    }

    /// iPad's bar, one 52 pt glass capsule: Favorite · filmstrip · Share · Trash. Trash sits
    /// at the far right, under the thumb, because it's used often.
    private func padBottomBar(_ a: Asset) -> some View {
        let fav = session.actions.isFavorite(a)
        return HStack(spacing: 0) {
            ViewerBarButton(
                icon: fav ? "heart.fill" : "heart", label: fav ? "Unfavorite" : "Favorite",
                tint: fav ? ViewerBarButton.heart : .white
            ) {
                toggleFavorite(a)
            }
            .symbolEffect(.bounce, value: fav)
            .needsUpload(!a.isOnlyOnPhone)
            filmstrip
            ViewerBarButton(icon: "square.and.arrow.up", label: "Share") { share.share([a.id], client: session.client) }
            ViewerBarButton(icon: "trash", label: "Delete", tint: ViewerBarButton.trash) { trashTapped() }
                .opacity(findingLocalCopy ? 0.5 : 1)
        }
        .padding(.horizontal, 4)
        .frame(height: 52)
        .glassCapsule(fill: 0.12)
        .frame(maxWidth: 560)
        .padding(.horizontal, 12)
        .padding(.bottom, 34)
    }

    // MARK: Spells

    private func spells(room: ViewerRoom) -> some View {
        let layout = spellsLayout(room)
        let photo = model.current.map { mediaRect($0, room: room) } ?? layout.photo
        return PhotoSpellsView(
            spells: model.spells, photoID: model.currentID, layout: layout,
            origin: CGPoint(x: photo.midX, y: photo.midY), comesOut: model.spells.comeOut,
            open: openSpell, close: putSpellsAway
        )
        // Back into the photo, all at once.
        .transition(
            .asymmetric(
                insertion: .identity,
                removal: reduceMotion
                    ? .opacity
                    : .modifier(
                        active: BackIntoPhoto(progress: 1), identity: BackIntoPhoto(progress: 0))))
    }

    private func bringSpellsOut() {
        guard !closing else { return }
        Haptics.tap()
        if backShown { turnBack() }
        livePlaying = false
        showStack = false
        model.faceTag = nil
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { model.spells.bringOut() }
    }

    private func putSpellsAway() {
        guard spellsOut else { return }
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { model.spells.putAway() }
    }

    /// The page closes for the spell and stays as it is, for the way back.
    private func openSpell(_ spell: PhotoSpell, button: CGPoint) {
        guard !closing else { return }
        closing = true
        Haptics.tap()
        model.spells.stayOut()
        SpellPassage.open(
            spell.opening.routes, from: requestAsLeft, button: button, router: router, reduceMotion: reduceMotion)
    }

    // MARK: More like this

    /// Smart search can look for photos like one the server has.
    private func hasMoreLikeThis(_ a: Asset) -> Bool { session.features.smartSearch && !a.isOnlyOnPhone }

    /// The page closes for More like this and stays as it is, for the way back. Opened from More like this, it goes back
    /// there, with this photo in the middle.
    private func openSimilar(_ a: Asset, button: CGPoint = .zero) {
        guard !closing else { return }
        if let page = request.similar {
            Haptics.tap()
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { page.move(to: a) }
            return close()
        }
        closing = true
        Haptics.tap()
        SpellPassage.open(
            [.similar(SimilarPhotos(photo: a, session: session))], from: requestAsLeft, button: button,
            router: router, reduceMotion: reduceMotion)
    }

    /// This page as it is now, to open again.
    private var requestAsLeft: ViewerRequest {
        var photo = request
        photo.model = model
        photo.photos = model.photos
        photo.index = model.index
        photo.soundStart = nil
        photo.onSoundEnd = nil
        return photo
    }

    // MARK: All photos

    /// The photo flies from its frame into its tile, while the Viewer closes behind a picture of itself. When it can't fly,
    /// that picture fades. Back leads to this page again.
    private func flyToAllPhotos(_ a: Asset, room: ViewerRoom) {
        guard !closing else { return }
        closing = true
        Haptics.tick()
        let photo = requestAsLeft, button = room.allPhotosButton
        func fade() { SpellPassage.openAllPhotos(at: a, from: photo, button: button, router: router) }
        guard !reduceMotion, !backShown, !model.pagerIsMoving, session.timeline.bucket(containing: a.id) != nil,
            let image = session.pipeline.cached(a.id, .preview) ?? session.pipeline.cached(a.id, .thumbnail)
        else { return fade() }
        let rect = mediaRect(a, room: room)
        flightAnchor.pose = PhotoFlightPose(assetID: a.id, image: image, frame: rect, opening: rect)
        // Before the flight covers the window.
        let picture = SpellPassage.window?.snapshotView(afterScreenUpdates: false)
        guard
            let flight = PhotoFlight(
                assetID: a.id, from: flightAnchor, cornerRadius: ViewerRoom.photoRadius,
                leaving: .color(Color(white: 0.12)))
        else { return fade() }
        router.openAllPhotos(
            at: a, from: photo, flying: flight, button: button, picture: picture)
    }

    /// iPad: back from All photos leads to the page underneath.
    private func showInAllPhotos(_ a: Asset) {
        router.revealInAllPhotosAfterViewer(a)
        close()
    }

    // MARK: The photo's other side

    /// The photo turning over, like a print: the back is exactly the photo's
    /// size. Its content is laid out at least 340 × 480 pt and scaled down to
    /// fit, so a small landscape print still holds everything.
    /// The back is the photo's size, but at least 300 × 420 pt (within the frame
    /// region), so a panorama's thin strip grows into a readable card as it turns.
    private func backRect(_ a: Asset, room: ViewerRoom) -> CGRect {
        let photo = mediaRect(a, room: room)
        let region = frameRegion(room, video: a.isVideo) ?? CGRect(origin: .zero, size: room.size)
        let w = min(region.width, max(photo.width, 300)), h = min(region.height, max(photo.height, 420))
        let x = min(max(region.minX, photo.midX - w / 2), region.maxX - w)
        let y = min(max(region.minY, photo.midY - h / 2), region.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func photoCard(_ a: Asset, room: ViewerRoom) -> some View {
        let shape = RoundedRectangle(cornerRadius: ViewerRoom.photoRadius, style: .continuous)
        let photo = mediaRect(a, room: room)
        let rect = backRect(a, room: room)
        let s = max(1, 340 / max(1, rect.width), 480 / max(1, rect.height))
        return FlipCard(progress: flip, from: photo, to: rect, flat: reduceMotion) {
            AssetImage(id: a.id, thumbhash: a.thumbhash, size: .preview)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        } back: {
            PhotoBack(
                asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? [], ink: session.ambient.accent,
                cornerRadius: ViewerRoom.photoRadius * s
            ) {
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
        let wait = !model.chromeVisible || spellsOut
        model.chromeVisible = true
        putSpellsAway()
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

    /// When the current photo moves across a capture gap (> 6 h), the small line at the top
    /// (iPad: the date capsule) briefly reads "Fri → Mon · 3 days".
    private func noteGap(from old: String?, to new: String?) {
        let photos = model.photos
        guard let old, let new, let j = photos.index(of: new, near: model.index, within: 400),
            let i = photos.index(of: old, near: j, within: 400), i != j
        else { return }
        let lo = min(i, j), hi = max(i, j)
        let dates = photos[lo..<hi + 1].map(\.localDate)
        let crossed = zip(dates, dates.dropFirst()).contains { earlier, later in
            GapBands.width(gapHours: abs(later.timeIntervalSince(earlier)) / 3600) > 0
        }
        guard crossed, let from = photos[safe: i]?.localDate, let to = photos[safe: j]?.localDate else { return }
        let label = GapBands.label(from: from, to: to)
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

    private var padTopBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(systemName: "chevron.down", label: "Close") { close() }
            Spacer()
            if let a = model.current { dateCapsule(a) }
            Spacer()
            moreMenu
        }
        .padding(.horizontal, 12)
    }

    /// iPad: date and place; tapping opens or closes the inspector.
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
                    Text(
                        [
                            AssetText.place(a, model.currentDetail).map { $0.components(separatedBy: ",").first ?? $0 },
                            typeLabel(a),
                        ].compactMap { $0 }.joined(separator: " · ")
                    )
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
        .accessibilityHint(turnOverHint)
    }

    private var turnOverHint: String {
        backShown ? "Turns the photo back over" : "Turns the photo over for place, people and camera details"
    }

    /// "Today, 15:12", "Yesterday, 09:30", "Thu, Dec 10, 18:42", "Jul 4, 2025, 21:05".
    private func dateTitle(_ a: Asset) -> String {
        let todayLocal = LocalClock.local(fromUTC: Date(), offsetHours: a.localOffsetHours)
        let days =
            LocalClock.calendar.dateComponents(
                [.day], from: LocalClock.startOfDay(a.localDate), to: LocalClock.startOfDay(todayLocal)
            ).day ?? 0
        let day: String
        switch days {
        case 0: day = "Today"
        case 1: day = "Yesterday"
        case 2..<7: day = LocalClock.string(a.localDate, .weekdayDayMonth)
        default:
            day =
                LocalClock.year(a.localDate) == LocalClock.year(todayLocal)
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

    /// iPad only: the iPhone has a button for each of these.
    private var moreMenu: some View {
        Menu {
            if let a = model.current {
                Button {
                    toggleFavorite(a)
                } label: {
                    Label(
                        session.actions.isFavorite(a) ? "Unfavorite" : "Favorite",
                        systemImage: session.actions.isFavorite(a) ? "heart.slash" : "heart")
                }
                .disabled(a.isOnlyOnPhone)
                Button {
                    share.share([a.id], client: session.client)
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button {
                    share.share([a.id], client: session.client)
                } label: {
                    Label("Download original", systemImage: "arrow.down.circle")
                }
                Button {
                    openDetails()
                } label: {
                    Label("Info", systemImage: "info.circle")
                }
                Button {
                    showInAllPhotos(model.stackOverride[a.id] ?? a)
                } label: {
                    Label("Show in All photos", systemImage: "photo.on.rectangle")
                }
                if hasMoreLikeThis(a) {
                    Button {
                        openSimilar(model.stackOverride[a.id] ?? a)
                    } label: {
                        Label("More like this", systemImage: "circle.hexagongrid")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    trashTapped()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .glassCircle(fill: 0.12)
        }
        .accessibilityLabel("More")
    }

    /// In the photo's bottom-right corner while it is only on this phone.
    private func notUploadedBadge(_ a: Asset, room: ViewerRoom) -> some View {
        let r = mediaRect(a, room: room)
        return MediaBadge {
            Image(systemName: Asset.notUploadedSymbol)
            Text("Not uploaded yet")
        }
        .padding(10)
        .frame(width: r.width, height: r.height, alignment: .bottomTrailing)
        .position(x: r.midX, y: r.midY)
        .allowsHitTesting(false)
    }

    /// Small badges on the photo's top-left corner: Live, RAW, Panorama, stack.
    @ViewBuilder private func badges(room: ViewerRoom) -> some View {
        if let a = model.current {
            let r = mediaRect(a, room: room)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if a.isLivePhoto {
                        Button {
                            Haptics.tap()
                            livePlayback.toggle()
                        } label: {
                            MediaBadge {
                                Image(
                                    systemName: livePlaying || liveArrivalPlaying
                                        ? "livephoto.play"
                                        : livePlayback ? "livephoto" : "livephoto.slash"
                                )
                                .contentTransition(.symbolEffect(.replace))
                                Text("LIVE")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Live playback")
                        .accessibilityValue(livePlayback ? "on" : "off")
                        .accessibilityHint(
                            "Turns playing Live Photos on arrival on or off. Touch and hold the photo to play with sound."
                        )
                    }
                    if model.currentDetail.map({ Asset(dto: $0).isRaw }) ?? a.isRaw {
                        MediaBadge { Text("RAW") }
                    }
                    if a.isPhotoSphere {
                        Button {
                            withAnimation(Motion.fade) { sphere = a }
                        } label: {
                            MediaBadge {
                                Image(systemName: "rotate.3d"); Text("360°")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo sphere")
                        .accessibilityHint("Opens the 360° view")
                    } else if a.isPanorama {
                        MediaBadge {
                            Image(systemName: "pano"); Text("PANO")
                        }.accessibilityLabel("Panorama")
                    }
                    if let n = a.stackCount, n > 1 {
                        Button {
                            showStack.toggle(); Task { await model.loadStack(a) }
                        } label: {
                            MediaBadge {
                                Image(systemName: "square.stack.3d.up.fill")
                                Text("\(stackPosition(a)) of \(n)")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 10).onEnded { v in
                                if v.translation.height < -10 { showStack = true; Task { await model.loadStack(a) } }
                            }
                        )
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
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10).strokeBorder(
                                            .white, lineWidth: (model.stackOverride[a.id]?.id ?? a.id) == s.id ? 2 : 0)
                                    )
                                    .onTapGesture { model.stackOverride[a.id] = s.id == a.id ? nil : s }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: max(80, min(r.width, room.size.width - 24) - 20), alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .glass(cornerRadius: 18, fill: 0.10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.leading, max(12, r.minX + 10))
            // Below iPad's top bar; on iPhone the frame is already below the date.
            .padding(.top, isPad ? max(r.minY, 106) : r.minY)
        }
    }

    private func stackPosition(_ a: Asset) -> Int {
        guard let sid = a.stackId, let items = model.stackAssets[sid] else { return 1 }
        let shown = model.stackOverride[a.id]?.id ?? a.id
        return (items.firstIndex { $0.id == shown } ?? 0) + 1
    }

    // MARK: Delete

    /// Trash: if the photo is also in this iPhone's Apple Photos, iOS's own
    /// delete prompt is the only confirmation and it goes to the Immich Trash;
    /// otherwise our Trash / Delete permanently sheet appears. A photo that is
    /// only on this iPhone has nothing but iOS's prompt.
    private func trashTapped() {
        guard let a = model.current, !findingLocalCopy else { return }
        findingLocalCopy = true
        Haptics.tap()
        let known = model.details[a.id].map { [a.id: $0] } ?? [:]
        Task {
            let result = await session.actions.deleteLocalCopies([a.id], known: known)
            findingLocalCopy = false
            switch result {
            case .noLocalCopies: confirmDelete = !a.isOnlyOnPhone
            case .declined: break
            case .deleted(let n): delete(a.id, force: false, onPhone: n)
            }
        }
    }

    private func delete(_ id: String, force: Bool, onPhone: Int = 0) {
        guard model.remove(id) else { return }
        // At once, so the timeline has dropped the photo too before the Viewer looks there for more.
        Task.immediate {
            if force {
                await session.actions.deletePermanently([id])
            } else {
                await onPhone > 0
                    ? session.actions.finishDeleting([id], onPhone: onPhone) : session.actions.moveToTrash([id])
            }
        }
        if model.photos.isEmpty { dismiss() }
    }
}

/// The spells on their way back into the photo above them.
private struct BackIntoPhoto: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content.scaleEffect(1 - 0.5 * progress, anchor: UnitPoint(x: 0.5, y: 0.4)).opacity(1 - progress)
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
                ZoomableImage(
                    image: image,
                    onZoom: { z in
                        onZoom(z)
                        if z > 1.3, !wantsFull { wantsFull = true }
                    }, onZoomActive: onZoomActive, onLongPress: onLongPress, onTap: onTap)
            } else {
                AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .thumbnail, contentMode: .fit)
                    .onTapGesture(perform: onTap)
            }
            if let vid = asset.livePhotoVideoId {
                LivePhotoOverlay(
                    videoId: vid, playing: $livePlaying, playsOnArrival: livePlaysOnArrival,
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
        let target =
            region.map { ViewerView.fittedRect(ratio: ratio, in: $0.size).offsetBy(dx: $0.minX, dy: $0.minY) } ?? full
        let s = full.width > 0 ? max(0.05, target.width / full.width) : 1
        let on = region != nil
        let shape = RoundedRectangle(cornerRadius: on ? ViewerRoom.photoRadius / s : 0, style: .continuous)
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
        CGRect(
            x: minX + (o.minX - minX) * t, y: minY + (o.minY - minY) * t,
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
    let photos: ViewerPhotos
    let progress: PageProgress
    let dimmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = min(max(0, progress.value), Double(max(0, photos.count - 1)))
        let i = Int(p.rounded(.down)), f = p - Double(i)
        let layers = [(photos[safe: i], 1 - f), (photos[safe: i + 1], f)]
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

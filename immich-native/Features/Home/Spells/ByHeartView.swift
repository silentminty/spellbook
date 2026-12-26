import SwiftUI
import UIKit

/// The By heart page: one favorite at a time, in a frame, arriving grey and taking its color back from the heart.
/// Spec: `docs/spells/by-heart.md`. The store (`ByHeartStore`) decides which favorite comes; this page draws the
/// arrival and the swipes.
struct ByHeartView: View {
    let opening: ByHeartOpening

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var touching = false

    @State private var share = ShareFlow()
    @State private var started = false
    @State private var trailBegun = false
    /// How far the photo on show sits from its place; the photo that arrives sits 400 pt on from it.
    @State private var travel: CGFloat = 0
    /// The favorite that is sliding out while the next one slides in.
    @State private var outgoing: ByHeartStore.Landing?
    /// +1 when the page moves on (left swipe), -1 when it goes back.
    @State private var slideDirection: CGFloat = 1
    /// 0 is grey, 1 is all color. The one value the arrival animates.
    @State private var progress: Double = 1
    @State private var captionOpacity: Double = 1
    @State private var arrival: Task<Void, Never>?
    @State private var drag = DragState.idle
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var photoRadius: CGFloat = 0

    private enum DragState { case idle, active, ignored }

    private static let shareSize: CGFloat = 44
    private static let shareMargin: CGFloat = 14

    private var store: ByHeartStore { session.byHeart }

    var body: some View {
        GeometryReader { geometry in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let layout = ByHeartPage.Layout.clearing(
                button: Self.shareSize, margin: Self.shareMargin, size: geometry.size, isPad: isPad)
            ZStack(alignment: .topLeading) {
                if store.current != nil || outgoing != nil {
                    stage(layout, width: geometry.size.width)
                } else if store.spellAvailability != nil {
                    emptyState(in: geometry.size)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .overlay(alignment: .topTrailing) { shareOrb }
        .background(Color(hex: 0x050408).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .shareFlow(share)
        .debugFlight { openAllPhotos() }
        .onAppear {
            store.tileOpening = nil
            router.tileFlight?.arrive(at: flightAnchor)
            guard !started else { return }
            started = true
            begin()
        }
        .onDisappear {
            store.tileOpening = nil
            // A page that is only covered (All photos pushed over it) keeps its trail; one that was popped ends it.
            finishArrival()
            let section = stackSection ?? router.section
            Task { @MainActor in
                let stillThere = (router.paths[section] ?? []).contains {
                    if case .byHeart = $0 { true } else { false }
                }
                if !stillThere { store.endTrail() }
            }
        }
        .onChange(of: store.revision) {
            if !trailBegun {
                begin()
            } else if store.current == nil, store.count > 0 {
                // A heart was given again after the last favorite was gone.
                moveOn()
            }
        }
        .onChange(of: store.current == nil) {
            // The favorite on show lost its heart or was deleted (in the Viewer, say): move on to the next one.
            if store.current == nil, trailBegun, store.count > 0 { moveOn() }
        }
        .onChange(of: touching) {
            // A drag the system cancelled (the swipe back began) never ends: settle back.
            guard !touching else { return }
            if drag == .active { settle() }
            drag = .idle
        }
    }

    // MARK: Stage

    private struct Placed: Identifiable {
        let landing: ByHeartStore.Landing
        let x: CGFloat
        let progress: Double
        let isShown: Bool
        var id: String { landing.photo.id }
    }

    /// The photos that are on the page: the one on show, and the one sliding in or out next to it.
    private var placed: [Placed] {
        guard let current = store.current else {
            return outgoing.map { [Placed(landing: $0, x: travel, progress: 1, isShown: true)] } ?? []
        }
        if let outgoing {
            return [
                Placed(landing: outgoing, x: travel, progress: 1, isShown: false),
                Placed(
                    landing: current, x: travel + ByHeartMotion.slideDistance * slideDirection, progress: progress,
                    isShown: true),
            ]
        }
        var list = [Placed(landing: current, x: travel, progress: progress, isShown: true)]
        let neighbor = travel < 0 ? store.peekForward() : travel > 0 ? store.peekBack() : nil
        if let neighbor, neighbor.photo.id != current.photo.id {
            let x = travel + (travel < 0 ? ByHeartMotion.slideDistance : -ByHeartMotion.slideDistance)
            list.append(Placed(landing: neighbor, x: x, progress: 0, isShown: false))
        }
        return list
    }

    private func stage(_ layout: ByHeartPage.Layout, width: CGFloat) -> some View {
        let shown = outgoing ?? store.current
        let caption = shown.map { ByHeartPage.caption(for: $0.photo, today: SpellDeckView.today()) }
        return ZStack(alignment: .topLeading) {
            if let shown {
                glow(for: shown, layout: layout)
            }
            ForEach(placed) { item in
                card(item, layout: layout)
            }
            PhotoFlightAnchorView(anchor: flightAnchor)
                .frame(width: layout.photo.width, height: layout.photo.height)
                .offset(x: layout.frame.minX + layout.photo.minX, y: layout.frame.minY + layout.photo.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onChange(of: ByHeartPage.Layout.photoRadius * layout.scale, initial: true) {
                    photoRadius = $1
                    flightAnchor.cornerRadius = $1
                }
            ByHeartHeart(progress: store.current == nil ? 1 : progress)
                .frame(width: ByHeartPage.Layout.heartSize, height: ByHeartPage.Layout.heartSize)
                .position(layout.heart)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            if let caption {
                captionView(caption, layout: layout, width: width)
            }
        }
        // The screen's edges stay free for the navigation controller's swipe back.
        .contentShape(Rectangle().inset(by: ByHeartMotion.edgeInset))
        .simultaneousGesture(swipe(width: width))
        .accessibilityElement(children: .contain)
    }

    private func card(_ item: Placed, layout: ByHeartPage.Layout) -> some View {
        let caption = ByHeartPage.caption(for: item.landing.photo, today: SpellDeckView.today())
        return ByHeartCardView(
            landing: item.landing, layout: layout, progress: reduceMotion ? 1 : item.progress,
            flightAnchor: item.isShown ? flightAnchor : nil,
            isAway: router.tilePhotoAway == item.landing.photo.id
        )
        .frame(width: layout.frame.width, height: layout.frame.height)
        .rotationEffect(.degrees(reduceMotion ? 0 : ByHeartMotion.tilt(at: item.x)))
        .offset(x: layout.frame.minX + item.x, y: layout.frame.minY)
        .transition(reduceMotion ? .opacity : .identity)
        .zIndex(item.isShown ? 1 : 0)
        // Only the photo on show is a button; a neighbor mid-slide is just a picture.
        .allowsHitTesting(item.isShown)
        .onTapGesture { if item.isShown { openViewer(item.landing) } }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!item.isShown)
        .accessibilityLabel(caption.accessibility)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { if item.isShown { openViewer(item.landing) } }
        .accessibilityAdjustableAction { direction in
            guard item.isShown else { return }
            switch direction {
            case .increment: step(.next)
            case .decrement: step(.back)
            @unknown default: break
            }
        }
    }

    private func glow(for landing: ByHeartStore.Landing, layout: ByHeartPage.Layout) -> some View {
        let look = ByHeartLooks.look(for: landing.photo)
        return RoundedRectangle(cornerRadius: ByHeartPage.Layout.cornerRadius * layout.scale, style: .continuous)
            .fill(look.start)
            .frame(width: layout.frame.width, height: layout.frame.height)
            .blur(radius: 40 * layout.scale)
            .opacity(outgoing == nil ? 0.5 * progress : 0)
            .animation(.easeOut(duration: 0.2), value: outgoing == nil)
            .position(x: layout.frame.midX, y: layout.frame.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func captionView(_ caption: ByHeartPage.Caption, layout: ByHeartPage.Layout, width: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(caption.title).titleStyle(34)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption.detail)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(2).minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
        }
        // The room between the heart and the bottom bar is fixed; larger text would run into both.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(width: max(0, min(width - 32, layout.frame.width)))
        .position(x: layout.frame.midX, y: layout.captionTop + ByHeartPage.Layout.captionHeight / 2 - 8)
        .opacity(reduceMotion ? 1 : captionOpacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func emptyState(in size: CGSize) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .font(.system(size: 30))
                .foregroundStyle(Color(hex: ByHeartMotion.greyHeart))
                .accessibilityHidden(true)
            Text("No favorites yet").titleStyle(34)
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: Bars

    private var bottomBar: some View {
        HStack(spacing: 10) {
            BackOrb(action: backAction)
            Spacer(minLength: 0)
            if store.count > 0 { allFavoritesButton }
            Spacer(minLength: 0)
            if store.current != nil {
                TimelineOrb { openAllPhotos() }
                    .accessibilityLabel("All photos")
            } else {
                // Keeps the middle button centered while the next favorite arrives.
                Color.clear.frame(width: DialStyle.height, height: DialStyle.height)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// The white capsule between the orbs. On a narrow screen or at a large text size it gives up its "All" and then
    /// shrinks, so it never pushes an orb off the page.
    private var allFavoritesButton: some View {
        let count = store.count
        return Button {
            Haptics.tick()
            withAnimation(reduceMotion ? Motion.fade : Motion.snappy) {
                router.push(.allFavorites, in: stackSection ?? router.section)
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                allFavoritesLabel(ByHeart.allFavoritesLabel(count))
                allFavoritesLabel(ByHeart.countLine(count))
                allFavoritesLabel(ByHeart.countLine(count)).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 18)
            .frame(minWidth: 44, minHeight: 44)
            .background(.white, in: Capsule())
            // A bar button: it grows with the text size up to a point, so a big number still fits between the orbs.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel(ByHeart.allFavoritesLabel(count))
        .accessibilityHint("Shows every favorite, by year")
    }

    private func allFavoritesLabel(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold))
            .foregroundStyle(.black)
            .lineLimit(1)
    }

    @ViewBuilder private var shareOrb: some View {
        if let landing = store.current {
            Button {
                Haptics.tap()
                share.share([landing.photo.id], client: session.client)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.shareSize, height: Self.shareSize)
                    .barGlass(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, Self.shareMargin)
            .accessibilityLabel("Share")
        }
    }

    // MARK: Opening

    /// Brings the favorite the page was opened at, or a first one when there is none on show. Starts the trail, and plays
    /// the arrival once unless the photo should stand still.
    private func begin() {
        guard !trailBegun else { return }
        let hadCurrent = store.current != nil
        let isAtPhoto = if case .photo(let id) = opening { store.arrive(at: id) != nil } else { false }
        if !isAtPhoto, !hadCurrent, store.arrive() == nil { return }
        store.beginTrail()
        trailBegun = true
        if isAtPhoto || (opening == .standingStill && hadCurrent) { return }
        guard !reduceMotion else { return }
        // The page is still sliding in; the grey photo waits for it.
        setInstantly {
            progress = 0; captionOpacity = 0
        }
        arrival = Task {
            do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
            await spreadColor()
        }
    }

    /// The favorite on show is gone: the next one arrives, without a slide.
    private func moveOn() {
        finishArrival()
        guard store.goForward() != nil else { return }
        announceCurrent()
        guard !reduceMotion else { return }
        setInstantly {
            progress = 0; captionOpacity = 0
        }
        arrival = Task {
            do { try await Task.sleep(for: .seconds(ByHeartMotion.hold)) } catch { return }
            await spreadColor()
        }
    }

    // MARK: Swiping

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if drag == .idle {
                    // Leave the screen's edges to the navigation controller's swipe back.
                    let inside =
                        value.startLocation.x > ByHeartMotion.edgeInset
                        && value.startLocation.x < width - ByHeartMotion.edgeInset
                    drag = inside ? .active : .ignored
                    if inside { finishArrival() }
                }
                guard drag == .active else { return }
                let sideways = abs(value.translation.width) > abs(value.translation.height)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    travel =
                        sideways && !reduceMotion
                        ? ByHeartMotion.travel(
                            forDrag: value.translation.width,
                            hasNext: store.peekForward() != nil, hasBack: store.peekBack() != nil)
                        : 0
                }
            }
            .onEnded { value in
                defer { drag = .idle }
                guard drag == .active else { return }
                let decision = ByHeartMotion.swipe(
                    translation: value.translation, velocity: value.velocity,
                    hasNext: store.peekForward() != nil, hasBack: store.peekBack() != nil)
                switch decision {
                case .settle: settle()
                case .next: commit(.next)
                case .back: commit(.back)
                }
            }
    }

    private func settle() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { travel = 0 }
    }

    /// A step without a finger, for VoiceOver.
    private func step(_ swipe: ByHeartMotion.Swipe) {
        finishArrival()
        guard (swipe == .next ? store.peekForward() : store.peekBack()) != nil else { return }
        commit(swipe)
    }

    /// Moves to the next or the previous favorite: the photo on show slides out, tilting, and the other slides in
    /// grey; then the heart beats and the color spreads.
    private func commit(_ swipe: ByHeartMotion.Swipe) {
        guard swipe != .settle, let old = store.current else { return settle() }
        let direction: CGFloat = swipe == .next ? 1 : -1
        let expected = swipe == .next ? store.peekForward()?.photo.id : nil
        let startedAt = travel
        if reduceMotion {
            // No slide: the next favorite crossfades in, in color.
            let landing = withAnimation(Motion.fade) {
                swipe == .next ? store.goForward(expecting: expected) : store.goBack()
            }
            travel = 0
            if landing != nil { announceCurrent() }
            return
        }
        var landing: ByHeartStore.Landing?
        setInstantly {
            landing = swipe == .next ? store.goForward(expecting: expected) : store.goBack()
            guard landing != nil else { return }
            outgoing = old
            slideDirection = direction
            progress = 0
        }
        guard landing != nil else { return settle() }
        announceCurrent()
        withAnimation(.easeOut(duration: 0.15)) { captionOpacity = 0 }
        let slide = ByHeartMotion.slideTime(from: startedAt)
        arrival = Task {
            withAnimation(.easeOut(duration: slide)) { travel = -ByHeartMotion.slideDistance * direction }
            do { try await Task.sleep(for: .seconds(slide + 0.02)) } catch { return }
            setInstantly {
                outgoing = nil
                travel = 0
            }
            await spreadColor()
        }
    }

    /// The heart turns pink and beats once, and the color spreads from it up through the photo.
    private func spreadColor() async {
        Haptics.tap()
        withAnimation(.easeInOut(duration: ByHeartMotion.colorDuration)) { progress = 1 }
        withAnimation(.easeOut(duration: ByHeartMotion.captionDuration).delay(ByHeartMotion.captionDelay)) {
            captionOpacity = 1
        }
        do { try await Task.sleep(for: .seconds(ByHeartMotion.colorDuration)) } catch { return }
        arrival = nil
    }

    /// Ends an arrival at once, wherever it is: the photo is in place and in color.
    private func finishArrival() {
        guard arrival != nil || outgoing != nil || progress < 1 else { return }
        arrival?.cancel()
        arrival = nil
        setInstantly {
            outgoing = nil
            travel = 0
            progress = 1
            captionOpacity = 1
        }
    }

    private func setInstantly(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    // MARK: Actions

    /// The photo leaves its frame and flies into its tile, unless another one is just sliding in.
    private func openAllPhotos() {
        guard let landing = store.current else { return }
        Haptics.tick()
        if outgoing != nil || travel != 0 { flightAnchor.pose = nil }
        router.flyToAllPhotos(
            landing.photo, from: flightAnchor, cornerRadius: photoRadius, leaving: .color(Color(white: 0.12)),
            timeline: session.timeline, reduceMotion: reduceMotion)
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home else { return nil }
        return { backToTile() }
    }

    /// The photo leaves its frame and returns into the tile, unless another one is just sliding in.
    private func backToTile() {
        let slides = outgoing != nil || travel != 0
        finishArrival()
        router.leave(.silver, from: slides ? nil : flightAnchor, reduceMotion: reduceMotion)
    }

    private func openViewer(_ landing: ByHeartStore.Landing) {
        router.openViewer(landing.photo, in: store.favorites)
    }

    private func announceCurrent() {
        guard voiceOver, let photo = store.current?.photo else { return }
        AccessibilityNotification.Announcement(
            ByHeartPage.caption(for: photo, today: SpellDeckView.today()).accessibility
        ).post()
    }
}

// MARK: - Looks

/// What a favorite's thumbhash gives the page: the frame's two colors and a stand-in picture. Kept for a while,
/// because the page asks for them on every change of its position.
@MainActor enum ByHeartLooks {
    struct Look {
        let start: Color
        let end: Color
        let placeholder: UIImage?
    }

    private static var cache: [String: Look] = [:]

    static func look(for asset: Asset) -> Look {
        let key = asset.thumbhash ?? ""
        if let hit = cache[key] { return hit }
        let decoded = asset.thumbhash.flatMap { Thumbhash.decode(base64: $0) }
        let colors = ByHeartPage.frameColors(from: decoded)
        let look = Look(
            start: Color(hex: colors.0), end: Color(hex: colors.1),
            placeholder: decoded.flatMap { Thumbhash.image(from: $0) })
        if cache.count > 300 { cache.removeAll() }
        cache[key] = look
        return look
    }
}

// MARK: - Card

/// One favorite in its frame. It loads its own photo when the store hasn't, and finds the face once the photo is
/// there. The look of the arrival is `ByHeartCard`, which animates alone.
private struct ByHeartCardView: View {
    let landing: ByHeartStore.Landing
    let layout: ByHeartPage.Layout
    let progress: Double
    /// Only for the photo on show.
    let flightAnchor: PhotoFlightAnchor?
    /// The photo is on its way from or to the Home tile; its frame is empty.
    let isAway: Bool

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: UIImage?
    @State private var face: CGRect?

    private var image: UIImage? { landing.image ?? loaded }
    private var shownFace: CGRect? { face ?? KnownFaces.known(in: image) }

    private var pose: PhotoFlightPose? {
        guard flightAnchor != nil, let image else { return nil }
        return PhotoFlightPose(
            assetID: landing.photo.id, image: image,
            frame: ByHeartPhoto.crop(image, face: shownFace, size: layout.photo.size))
    }

    var body: some View {
        let look = ByHeartLooks.look(for: landing.photo)
        ByHeartCard(
            progress: progress,
            photo: ByHeartPhoto(
                image: image, placeholder: look.placeholder, face: shownFace, size: layout.photo.size,
                isVideo: landing.photo.isVideo),
            layout: layout, colors: (look.start, look.end), isAway: isAway
        )
        .onChange(of: pose, initial: true) { if let pose { flightAnchor?.pose = pose } }
        .task(id: landing.photo.id) {
            guard landing.image == nil else { return }
            let pipeline = session.pipeline
            let id = landing.photo.id
            if let hit = pipeline.bestCached(id) {
                loaded = hit
                return
            }
            var result = try? await pipeline.image(id, .preview)
            if result == nil, !Task.isCancelled { result = try? await pipeline.image(id, .thumbnail) }
            guard !Task.isCancelled, let result else { return }
            loaded = result
        }
        .task(id: image.map(ObjectIdentifier.init)) {
            guard let image else {
                face = nil
                return
            }
            let detected = await KnownFaces.largest(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { face = detected }
        }
    }
}

/// The frame, the grey that fades from it, and the photo whose color spreads in from a circle at its bottom. The only
/// thing that changes while it arrives is `progress`, which SwiftUI animates inside this view.
private struct ByHeartCard: View, Animatable {
    var progress: Double
    let photo: ByHeartPhoto
    let layout: ByHeartPage.Layout
    let colors: (Color, Color)
    let isAway: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let scale = layout.scale
        let outer = RoundedRectangle(cornerRadius: ByHeartPage.Layout.cornerRadius * scale, style: .continuous)
        ZStack(alignment: .topLeading) {
            outer.fill(
                LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            if progress < 1 {
                outer.fill(
                    LinearGradient(
                        colors: [Color(hex: ByHeartMotion.greyFrame.0), Color(hex: ByHeartMotion.greyFrame.1)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .opacity(ByHeartMotion.greyFrameOpacity(progress: progress))
            }
            outer.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.5), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
            photoLayers(scale: scale)
                .opacity(isAway ? 0 : 1)
                .frame(width: layout.photo.width, height: layout.photo.height)
                .clipShape(RoundedRectangle(cornerRadius: ByHeartPage.Layout.photoRadius * scale, style: .continuous))
                .offset(x: layout.photo.minX, y: layout.photo.minY)
        }
        .frame(width: layout.frame.width, height: layout.frame.height)
        .shadow(color: .black.opacity(0.5), radius: 26 * scale, y: 14 * scale)
    }

    @ViewBuilder private func photoLayers(scale: CGFloat) -> some View {
        if progress >= 1 {
            photo
        } else {
            ZStack {
                photo
                    .saturation(ByHeartMotion.greySaturation)
                    .colorMultiply(Color(white: ByHeartMotion.greyBrightness))
                    .contrast(ByHeartMotion.greyContrast)
                photo.mask { spreadMask(scale: scale) }
            }
        }
    }

    /// A circle centered at the photo's half width and 106% of its height, growing from the heart. Color is solid
    /// inside it and fades out over 150 pt at its edge.
    private func spreadMask(scale: CGFloat) -> some View {
        let spread = ByHeartMotion.spread(progress: progress, scale: scale)
        let radius = max(spread.radius, 0.001)
        return Rectangle().fill(
            RadialGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: min(1, spread.solid / radius)),
                    .init(color: .clear, location: 1),
                ],
                center: UnitPoint(x: 0.5, y: ByHeartMotion.centerHeight),
                startRadius: 0, endRadius: radius))
    }
}

/// The photo, cropped to fill, with the largest face kept in view; its thumbhash stands in until it loads.
struct ByHeartPhoto: View {
    let image: UIImage?
    let placeholder: UIImage?
    let face: CGRect?
    let size: CGSize
    let isVideo: Bool
    /// Where the face (or the middle of the photo) sits in the frame, in unit coordinates.
    var anchor = CGPoint(x: 0.5, y: 0.5)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(white: 0.12)
            if let placeholder { picture(placeholder, face: nil) }
            if let image { picture(image, face: face).transition(.opacity) }
            if isVideo {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(12)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeOut(duration: 0.25), value: image != nil)
    }

    static func crop(_ picture: UIImage, face: CGRect?, size: CGSize, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5))
        -> CGRect
    {
        let focus = face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
        return SpinProjector.fillRect(
            image: picture.size, in: CGRect(origin: .zero, size: size), focus: focus,
            anchor: face == nil ? CGPoint(x: 0.5, y: 0.5) : anchor)
    }

    private func picture(_ picture: UIImage, face: CGRect?) -> some View {
        let crop = Self.crop(picture, face: face, size: size, anchor: anchor)
        return Image(uiImage: picture)
            .resizable()
            .frame(width: crop.width, height: crop.height)
            .position(x: crop.midX, y: crop.midY)
            .frame(width: size.width, height: size.height)
    }
}

/// The small heart under the frame: grey until the beat, then pink, beating once.
private struct ByHeartHeart: View, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: ByHeartPage.Layout.heartSize))
            .foregroundStyle(
                Color(hex: ByHeartMotion.greyHeart)
                    .mix(with: Color(hex: ByHeartMotion.pinkHeart), by: ByHeartMotion.heartPinkness(progress: progress))
            )
            .scaleEffect(ByHeartMotion.heartScale(progress: progress))
    }
}

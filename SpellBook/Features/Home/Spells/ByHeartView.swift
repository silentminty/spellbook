import SwiftUI
import UIKit

/// The By heart page: a wall of favorites, one large and smaller ones around it, arriving grey and taking their color
/// back from the heart; every favorite by year is further down the same page.
/// Spec: `docs/spells/by-heart.md`. The store (`ByHeartStore`) decides which favorites come; `ByHeartWall` where they
/// hang; this page draws the arrival, the swipes and the trades.
struct ByHeartView: View {
    let opening: ByHeartOpening

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var touching = false

    @State private var share = ShareFlow()
    @State private var years = ByHeartYears.none
    @State private var selection = SelectionModel()
    /// The wall is scrolled away, and the years are on screen.
    @State private var isPastWall = false
    @State private var started = false
    @State private var trailBegun = false
    /// How far the wall on show sits from its place; the wall that arrives sits a page's width on from it.
    @State private var travel: CGFloat = 0
    /// The wall that is sliding out while the next one slides in.
    @State private var outgoing: Hung?
    /// +1 when the page moves on (left swipe), -1 when it goes back.
    @State private var slideDirection: CGFloat = 1
    /// How far apart two walls hang.
    @State private var distance: CGFloat = 400
    /// 0 is grey, 1 is all color. The one value the arrival animates.
    @State private var progress: Double = 1
    /// The heart's beat when two photos trade places, 0 to 1.
    @State private var tradeBeat: Double = 1
    @State private var captionOpacity: Double = 1
    @State private var arrival: Task<Void, Never>?
    @State private var drag = DragState.idle
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var photoRadius: CGFloat = 0

    private enum DragState { case idle, active, ignored }

    /// A large favorite with the wall around it.
    private struct Hung {
        let landing: ByHeartStore.Landing
        let wall: ByHeart.Wall
    }

    private static let shareSize: CGFloat = 44
    private static let shareMargin: CGFloat = 14

    private var store: ByHeartStore { session.byHeart }

    private func hung(_ landing: ByHeartStore.Landing) -> Hung {
        Hung(landing: landing, wall: store.wall(around: landing.photo.id))
    }

    var body: some View {
        GeometryReader { geometry in
            let page = Page(size: geometry.size, insets: geometry.safeAreaInsets)
            PhotoSectionGrid(
                sections: years.years, sectionID: \.year,
                jumpRows: years.jumpRows, jumpSubtitle: ByHeart.countLine(years.total),
                jumpHint: "Shows the years on this page",
                initialSection: nil,
                selection: selection, openTimeline: openTimeline,
                cover: cover
            ) {
                wallArea(page)
            } sectionContent: { year, layout in
                ByHeartYearSection(
                    year: year, layout: layout, selection: selection,
                    open: { router.openViewer($0, in: store.favorites) })
            }
            .onChange(of: page.distance, initial: true) { distance = $1 }
        }
        .overlay(alignment: .topTrailing) {
            if !isPastWall, !selection.isSelecting { shareOrb.transition(.opacity) }
        }
        .animation(Motion.fade, value: isPastWall)
        .background(Color(hex: 0x050408).ignoresSafeArea())
        .background { if !isPastWall { arrowKeys } }
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .shareFlow(share)
        .focusedSceneValue(\.selectionModel, selection)
        .debugFlight { openAllPhotos() }
        .task(id: store.revision) {
            let favorites = store.favorites
            let updated = await Task.detached(priority: .userInitiated) { ByHeartYears(favorites: favorites) }.value
            guard !Task.isCancelled else { return }
            years = updated
        }
        .task(id: store.next?.photo.id) { await prepareNextWall() }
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

    // MARK: Wall

    /// The page's measurements that the wall needs.
    private struct Page {
        let size: CGSize
        let insets: EdgeInsets

        /// The years begin this far above the bottom of the screen, so their first photos peek in.
        private var peek: CGFloat { ByHeartWall.isCompact(size) ? 26 : 34 }
        /// The wall ends where the years peek in; the grid leaves 18 pt between them.
        var wallHeight: CGFloat { max(0, size.height + insets.bottom - peek - 18) }
        var distance: CGFloat { size.width + insets.leading + insets.trailing + 40 }
        var outside: ByHeartWall.Outside {
            ByHeartWall.Outside(top: insets.top, leading: insets.leading, trailing: insets.trailing)
        }
    }

    private struct Placed: Identifiable {
        let hung: Hung
        let x: CGFloat
        let progress: Double
        let isShown: Bool
        var id: Int { hung.wall.id }
    }

    @ViewBuilder private func wallArea(_ page: Page) -> some View {
        Group {
            if store.current != nil || outgoing != nil {
                stage(page)
            } else if store.spellAvailability != nil {
                emptyState(in: page.size)
            } else {
                Color.clear
            }
        }
        .frame(width: page.size.width, height: page.wallHeight, alignment: .topLeading)
    }

    /// The walls that are on the page: the one on show, and the one sliding in or out next to it.
    private var placed: [Placed] {
        guard let current = store.current.map(hung) else {
            return outgoing.map { [Placed(hung: $0, x: travel, progress: 1, isShown: true)] } ?? []
        }
        if let outgoing, outgoing.wall.id != current.wall.id {
            return [
                Placed(hung: outgoing, x: travel, progress: 1, isShown: false),
                Placed(hung: current, x: travel + distance * slideDirection, progress: progress, isShown: true),
            ]
        }
        var list = [Placed(hung: current, x: travel, progress: progress, isShown: true)]
        let neighbor = travel < 0 ? store.peekForward() : travel > 0 ? store.peekBack() : nil
        if let neighbor = neighbor.map(hung), neighbor.wall.id != current.wall.id {
            let x = travel + (travel < 0 ? distance : -distance)
            list.append(Placed(hung: neighbor, x: x, progress: 0, isShown: false))
        }
        return list
    }

    private func stage(_ page: Page) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(placed) { item in
                wall(item, page: page)
                    .offset(x: item.x)
                    .transition(reduceMotion ? .opacity : .identity)
                    .zIndex(item.isShown ? 1 : 0)
                    // Only the wall on show has buttons; a neighbor mid-slide is just a picture.
                    .allowsHitTesting(item.isShown)
                    .accessibilityHidden(!item.isShown)
            }
        }
        .frame(width: page.size.width, height: page.wallHeight, alignment: .topLeading)
        // The screen's edges stay free for the navigation controller's swipe back.
        .contentShape(Rectangle().inset(by: ByHeartMotion.edgeInset))
        .simultaneousGesture(swipe(width: page.size.width))
        .accessibilityElement(children: .contain)
    }

    private func wall(_ item: Placed, page: Page) -> some View {
        let large = item.hung.landing.photo
        let others = Array(item.hung.wall.others.prefix(ByHeartWall.capacity(page.size)))
        let layout = ByHeartWall(
            size: page.size, outside: page.outside, ratio: large.ratio, others: others.map(\.ratio))
        let caption = ByHeartPage.caption(for: large, today: SpellDeckView.today())
        let progress = reduceMotion ? 1 : item.progress
        return ZStack(alignment: .topLeading) {
            glow(for: large, at: layout.large.frame, opacity: 0.45 * progress)
            ForEach([large] + others.prefix(layout.others.count)) { asset in
                let isLarge = asset.id == large.id
                let place =
                    isLarge
                    ? layout.large : layout.others[others.firstIndex { $0.id == asset.id } ?? 0]
                card(asset, item: item, isLarge: isLarge, place: place, caption: caption)
            }
            if item.isShown {
                PhotoFlightAnchorView(anchor: flightAnchor)
                    .frame(width: layout.large.photo.width, height: layout.large.photo.height)
                    .offset(x: layout.large.photo.minX, y: layout.large.photo.minY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onChange(of: layout.large.photoRadius, initial: true) {
                        photoRadius = $1
                        flightAnchor.cornerRadius = $1
                    }
            }
            greyness(progress, around: layout.heart, page: page)
            ByHeartHeart(progress: progress, trade: item.isShown ? tradeBeat : 1)
                .frame(width: ByHeartWall.heartSize, height: ByHeartWall.heartSize)
                .position(layout.heart)
                .zIndex(4)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            captionView(caption, layout: layout)
                .opacity(reduceMotion || !item.isShown ? (item.progress < 1 && !reduceMotion ? 0 : 1) : captionOpacity)
                .zIndex(4)
        }
        .frame(width: page.size.width, height: page.wallHeight, alignment: .topLeading)
    }

    private func card(
        _ asset: Asset, item: Placed, isLarge: Bool, place: ByHeartWall.Place, caption: ByHeartPage.Caption
    ) -> some View {
        ByHeartCardView(
            asset: asset, prepared: isLarge ? item.hung.landing.image : nil, isLarge: isLarge, place: place,
            flightAnchor: isLarge && item.isShown ? flightAnchor : nil,
            isAway: isLarge && router.tilePhotoAway == asset.id
        )
        .frame(width: place.frame.width, height: place.frame.height)
        .contentShape(RoundedRectangle(cornerRadius: place.radius, style: .continuous))
        .hoverEffect(.lift, isEnabled: !isLarge)
        .onTapGesture { tap(asset, isLarge: isLarge) }
        .position(x: place.frame.midX, y: place.frame.midY)
        .zIndex(isLarge ? 2 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLarge ? caption.accessibility : asset.accessibilityLabel)
        .accessibilityHint(isLarge ? "" : "Makes this the large photo")
        .accessibilityAddTraits(.isButton)
        .accessibilitySortPriority(isLarge ? 1 : 0)
        .accessibilityAction { tap(asset, isLarge: isLarge) }
        // On every photo: a modifier only the large one has would make a new view of it when two trade places.
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(.next)
            case .decrement: step(.back)
            @unknown default: break
            }
        }
    }

    private func glow(for asset: Asset, at frame: CGRect, opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 40, style: .continuous)
            .fill(ByHeartLooks.look(for: asset).start)
            .frame(width: frame.width, height: frame.height)
            .blur(radius: 50)
            .opacity(opacity)
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Takes the color out of the wall behind it, except in a circle that grows from the heart.
    private func greyness(_ progress: Double, around heart: CGPoint, page: Page) -> some View {
        let over: CGFloat = 80
        let left = page.insets.leading + over, top = page.insets.top + over
        let size = CGSize(
            width: page.size.width + left + page.insets.trailing + over, height: page.wallHeight + top)
        let center = CGPoint(x: heart.x + left, y: heart.y + top)
        return ByHeartGreyness(
            progress: progress, center: center, size: size, reach: ByHeartMotion.reach(from: center, in: size)
        )
        .frame(width: size.width, height: size.height)
        .offset(x: -left, y: -top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(3)
    }

    private func captionView(_ caption: ByHeartPage.Caption, layout: ByHeartWall) -> some View {
        VStack(spacing: 2) {
            Text(caption.title).titleStyle(34)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption.detail)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(2).minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
        }
        .id(caption.accessibility)
        .transition(.opacity)
        // The room between the heart and the photos below is fixed; larger text would run into both.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(width: layout.captionWidth)
        .position(x: layout.heart.x, y: layout.captionTop + ByHeartWall.captionHeight / 2 - 4)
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

    /// Loads the small photos of the wall that comes next, while this one is on screen.
    private func prepareNextWall() async {
        guard let next = store.next?.photo.id else { return }
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        for asset in store.wall(around: next).others.prefix(ByHeartWall.mostOthers) {
            guard !Task.isCancelled else { return }
            _ = try? await session.pipeline.image(asset.id, .preview, maxPixel: ByHeartCardView.smallPixels)
        }
    }

    // MARK: Bars

    private var cover: PhotoSectionGridCover {
        let count = store.count
        return PhotoSectionGridCover(
            openLabels: count > 0 ? [ByHeart.allFavoritesLabel(count), ByHeart.countLine(count)] : [],
            openHint: "Shows every favorite, by year",
            closeLabel: "Back to the wall",
            back: backAction,
            openAllPhotos: store.current == nil ? nil : { openAllPhotos() },
            isScrollLocked: drag == .active,
            isPast: $isPastWall)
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

    /// The arrow keys change the wall.
    private var arrowKeys: some View {
        Group {
            Button("Next wall") { step(.next) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Wall before") { step(.back) }.keyboardShortcut(.leftArrow, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                    // Up and down scrolls the page; the first points decide which it is.
                    let sideways = abs(value.translation.width) > abs(value.translation.height)
                    drag = inside && sideways ? .active : .ignored
                    if drag == .active { finishArrival() }
                }
                guard drag == .active else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    travel =
                        !reduceMotion
                        ? ByHeartMotion.travel(
                            forDrag: value.translation.width, distance: distance,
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

    /// A step without a finger, for VoiceOver and the arrow keys.
    private func step(_ swipe: ByHeartMotion.Swipe) {
        finishArrival()
        guard (swipe == .next ? store.peekForward() : store.peekBack()) != nil else { return }
        commit(swipe)
    }

    /// Moves to the next or the previous wall: the one on show slides out, and the other slides in grey; then the heart beats and the color spreads.
    private func commit(_ swipe: ByHeartMotion.Swipe) {
        guard swipe != .settle, let old = store.current.map(hung) else { return settle() }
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
        setInstantly { captionOpacity = 0 }
        let slide = ByHeartMotion.slideTime(from: startedAt, distance: distance)
        arrival = Task {
            withAnimation(.easeOut(duration: slide)) { travel = -distance * direction }
            do { try await Task.sleep(for: .seconds(slide + 0.02)) } catch { return }
            setInstantly {
                outgoing = nil
                travel = 0
            }
            await spreadColor()
        }
    }

    /// The heart turns pink and beats once, and the color spreads from it over the wall.
    private func spreadColor() async {
        Haptics.tap()
        withAnimation(.easeInOut(duration: ByHeartMotion.colorDuration)) { progress = 1 }
        withAnimation(.easeOut(duration: ByHeartMotion.captionDuration).delay(ByHeartMotion.captionDelay)) {
            captionOpacity = 1
        }
        do { try await Task.sleep(for: .seconds(ByHeartMotion.colorDuration)) } catch { return }
        arrival = nil
    }

    /// Ends an arrival at once, wherever it is: the wall is in place and in color.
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

    // MARK: Trading places

    /// The large photo opens in the Viewer; a small one trades places with it, and the heart beats.
    private func tap(_ asset: Asset, isLarge: Bool) {
        finishArrival()
        if isLarge { return router.openViewer(asset, in: store.favorites) }
        Haptics.tap()
        withAnimation(reduceMotion ? nil : .spring(response: ByHeartMotion.tradeDuration, dampingFraction: 0.86)) {
            _ = store.enlarge(asset.id)
        }
        announceCurrent()
        guard !reduceMotion else { return }
        setInstantly { tradeBeat = 0 }
        withAnimation(.easeInOut(duration: ByHeartMotion.tradeDuration)) { tradeBeat = 1 }
    }

    // MARK: Actions

    /// All photos on the newest favorite of the year in view.
    private func openTimeline(_ year: Int) {
        if let day = ByHeart.timelineDay(year: year, in: years.sections) { router.openAllPhotos(on: day) }
    }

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
        let slides = outgoing != nil || travel != 0 || isPastWall
        finishArrival()
        router.leave(.silver, from: slides ? nil : flightAnchor, reduceMotion: reduceMotion)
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

/// One favorite in its frame, large or small. It loads its own photo unless the store has a better one. When it trades
/// places with the large one, only its `place` changes, which SwiftUI animates.
private struct ByHeartCardView: View {
    /// Enough for a small photo on any screen; far less memory than the whole preview.
    static let smallPixels = 900

    let asset: Asset
    /// The store's picture of the large favorite.
    let prepared: UIImage?
    let isLarge: Bool
    let place: ByHeartWall.Place
    /// Only for the large photo of the wall on show.
    let flightAnchor: PhotoFlightAnchor?
    /// The photo is on its way from or to the Home tile; its frame is empty.
    let isAway: Bool

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: UIImage?
    @State private var face: CGRect?

    /// The sharper of the two: a photo that just became large may have only a thumbnail in the store.
    private var image: UIImage? {
        guard let prepared else { return loaded }
        guard let loaded else { return prepared }
        return loaded.size.width * loaded.scale > prepared.size.width * prepared.scale ? loaded : prepared
    }
    private var shownFace: CGRect? { face ?? KnownFaces.known(in: image) }

    private var pose: PhotoFlightPose? {
        guard flightAnchor != nil, let image else { return nil }
        return PhotoFlightPose(
            assetID: asset.id, image: image,
            frame: ByHeartPhoto.crop(image, face: shownFace, size: place.photo.size))
    }

    var body: some View {
        let look = ByHeartLooks.look(for: asset)
        let outer = RoundedRectangle(cornerRadius: place.radius, style: .continuous)
        ByHeartPhoto(
            image: image, placeholder: look.placeholder, face: shownFace, size: place.photo.size, isVideo: asset.isVideo
        )
        .opacity(isAway ? 0 : 1)
        .clipShape(RoundedRectangle(cornerRadius: place.photoRadius, style: .continuous))
        .padding(place.inset)
        .background {
            outer.fill(
                LinearGradient(colors: [look.start, look.end], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .shadow(color: .black.opacity(0.5), radius: isLarge ? 26 : 12, y: isLarge ? 14 : 7)
        }
        .overlay {
            outer.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.5), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        }
        .onChange(of: pose, initial: true) { if let pose { flightAnchor?.pose = pose } }
        .task(id: asset.id) { await load() }
        .task(id: isLarge ? image.map(ObjectIdentifier.init) : nil) {
            // A small photo keeps nearly its own shape, so only the large one looks for a face to keep in view.
            guard isLarge, let image else { return }
            let detected = await KnownFaces.largest(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { face = detected }
        }
    }

    private func load() async {
        let pipeline = session.pipeline, id = asset.id
        if let hit = pipeline.cached(id, .preview, maxPixel: Self.smallPixels) ?? pipeline.cached(id, .preview) {
            loaded = hit
            return
        }
        loaded = pipeline.bestCached(id)
        // A failed load is tried again while the photo is still on screen.
        for delay in [0, 500, 2000] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard !Task.isCancelled else { return }
            if let image = try? await pipeline.image(id, .preview, maxPixel: Self.smallPixels) {
                if !Task.isCancelled { loaded = image }
                return
            }
        }
        // No preview on the server: the thumbnail has to do.
        if loaded == nil, !Task.isCancelled { loaded = try? await pipeline.image(id, .thumbnail) }
    }
}

/// Lies over a wall and takes its color and some of its light, except in a circle with a soft edge that grows from
/// `center` as `progress` goes from 0 to 1.
private struct ByHeartGreyness: View, Animatable {
    var progress: Double
    let center: CGPoint
    let size: CGSize
    let reach: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        // Decided here, where `progress` is the animated value: outside, it would be gone as soon as the color starts.
        if progress < 1 {
            ZStack {
                shade(.gray, 1).blendMode(.saturation)
                shade(.black, 1 - ByHeartMotion.greyBrightness)
            }
        }
    }

    private func shade(_ color: Color, _ opacity: Double) -> some View {
        let spread = ByHeartMotion.spread(progress: progress, reach: reach)
        let radius = max(spread.radius, 0.001)
        return Rectangle().fill(
            RadialGradient(
                stops: [
                    .init(color: color.opacity(0), location: 0),
                    .init(color: color.opacity(0), location: min(1, spread.solid / radius)),
                    .init(color: color.opacity(opacity), location: 1),
                ],
                center: UnitPoint(x: center.x / max(1, size.width), y: center.y / max(1, size.height)),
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

/// The small heart under the large photo: grey until the beat, then pink, beating once. It beats again when two photos
/// trade places.
private struct ByHeartHeart: View, Animatable {
    var progress: Double
    var trade: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, trade) }
        set { (progress, trade) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: ByHeartWall.heartSize))
            .foregroundStyle(
                Color(hex: ByHeartMotion.greyHeart)
                    .mix(with: Color(hex: ByHeartMotion.pinkHeart), by: ByHeartMotion.heartPinkness(progress: progress))
            )
            .scaleEffect(ByHeartMotion.heartScale(progress: progress) * ByHeartMotion.heartScale(progress: trade))
    }
}

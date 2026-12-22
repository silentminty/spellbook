import AVFoundation
import SwiftUI

struct LivePortraitsView: View {
    let initialAssetID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var galleries: Galleries?
    @State private var room: Room = .all
    /// The face picked in the People room; nil shows every Live Photo with a named person.
    @State private var person: PersonInfo?
    @State private var personGallery: PersonGallery?
    @State private var namedGallery: LivePortraitGallery?
    @State private var buildRequest: BuildRequest?
    @State private var hasChangedRoom = false
    @State private var focus: WallFocus?
    @State private var closer: Closer?
    @State private var closerLifted = false
    @State private var wallFrame: CGRect = .zero
    /// The wall's pinch zoom, kept while the page is open and across rooms.
    @State private var zoom: CGFloat = 1
    /// What the wall and its month strip tell each other (see `WallState`).
    @State private var wallState = WallState()
    @State private var video = VideoController()

    private static let space = "livePortraits.page"

    private enum Room { case all, favorites, people }

    /// Which hang is on the wall. The People room hangs everyone with a name until a face is picked.
    private enum WallKey: Hashable { case all, favorites, named, person(String) }

    private struct Closer: Equatable {
        var index: Int
        /// Where the portrait's photo sits on the wall, in page coordinates.
        var origin: CGRect
    }

    private nonisolated struct BuildRequest: Equatable, Sendable {
        let height: Int
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
    }

    private nonisolated struct Galleries: Sendable {
        let all: LivePortraitGallery
        let favorites: LivePortraitGallery
    }

    private nonisolated struct PersonGallery: Sendable {
        let id: String
        let gallery: LivePortraitGallery
    }

    private struct PersonLoadKey: Equatable {
        let personID: String?
        let request: BuildRequest?
    }

    private struct NamedLoadKey: Equatable {
        let active: Bool
        let request: BuildRequest?
        let named: [String]
    }

    private var wallKey: WallKey {
        switch room {
        case .all: .all
        case .favorites: .favorites
        case .people: person.map { .person($0.id) } ?? .named
        }
    }

    private var gallery: LivePortraitGallery? {
        switch wallKey {
        case .all: galleries?.all
        case .favorites: galleries?.favorites
        case .named: namedGallery
        case .person(let id): personGallery?.id == id ? personGallery?.gallery : nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            heading
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)

            Rectangle().fill(LivePortraitGalleryStyle.gilt).frame(height: 4)
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let request = BuildRequest(height: Int(geometry.size.height.rounded()), revision: session.library.revision,
                                           removed: session.actions.removedIDs, favorites: session.actions.favoriteOverrides)
                ZStack {
                    if let gallery {
                        if gallery.assets.isEmpty {
                            Text(person.map { "No Live Photos of \($0.displayName) yet" }
                                 ?? (room == .people ? "No Live Photos of named people yet" : "No Live Photos"))
                                .font(.subheadline)
                                .foregroundStyle(Tokens.textSecondary)
                                .transition(.opacity)
                        } else {
                            LivePortraitGalleryWall(
                                gallery: gallery, wall: gallery.wall.zoomed(zoom, height: geometry.size.height), zoom: $zoom,
                                state: wallState,
                                viewportWidth: geometry.size.width, viewportHeight: geometry.size.height,
                                wallOrigin: wallFrame.origin,
                                initialAssetID: hasChangedRoom ? nil : initialAssetID, focus: focus,
                                liftedID: closer.flatMap { gallery.assets.indices.contains($0.index) ? gallery.assets[$0.index].id : nil },
                                paused: closer != nil, video: video
                            ) { index, rect in
                                stepCloser(index, from: rect)
                            }
                            .id(wallKey)
                            .transition(.opacity)
                        }
                    } else {
                        ProgressView().accessibilityLabel("Loading Live portraits")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { wallFrame = $0 }
                .task(id: request) { await buildGalleries(request) }
            }

            HStack(spacing: 8) {
                BackOrb(icon: SpellLore.emblem(.livePortraits))
                if let gallery, !gallery.assets.isEmpty {
                    WallRuler(map: gallery.scrub, state: wallState)
                        .id(wallKey)
                } else {
                    Spacer(minLength: 0)
                }
            }
                .padding(.leading, 12)
                .padding(.trailing, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background {
                    LinearGradient(colors: [Color(hex: 0x1E130E), Color(hex: 0x100A08)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
                .overlay(alignment: .top) {
                    Rectangle().fill(LivePortraitGalleryStyle.gilt).frame(height: 1)
                        .accessibilityHidden(true)
                }
        }
        .blur(radius: closerLifted ? 14 : 0)
        .accessibilityHidden(closer != nil)
        .background {
            RadialGradient(colors: [Color(hex: 0x523523), Color(hex: 0x2B1C15), Color(hex: 0x150D0A)],
                           center: .top, startRadius: 20, endRadius: 690)
                .ignoresSafeArea()
        }
        .overlay {
            if let closer, let gallery, !gallery.assets.isEmpty {
                LivePortraitsStepCloser(
                    assets: gallery.assets,
                    index: Binding(get: { closer.index }, set: { self.closer?.index = $0 }),
                    origin: closer.origin, lifted: $closerLifted, video: video,
                    onMove: { next in
                        self.closer?.origin = centeredRect(next, in: gallery)
                        focus = WallFocus(assetID: gallery.assets[next].id)
                    },
                    onOpen: { router.openViewer(gallery.assets, at: min(closer.index, gallery.assets.count - 1)) },
                    onClosed: { self.closer = nil }
                )
                .transition(.identity)
            }
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .task(id: PersonLoadKey(personID: person?.id, request: buildRequest)) { await loadPerson() }
        .task(id: NamedLoadKey(active: room == .people && person == nil, request: buildRequest,
                               named: session.people.named.map(\.id))) { await loadNamed() }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Live portraits").titleStyle(48, casing: nil)
                .accessibilityAddTraits(.isHeader)
            Text(LivePortraits.subtitle(count: gallery?.assets.count ?? 0, personName: person?.displayName))
                .font(.subheadline)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .contentTransition(.numericText())
                .opacity(gallery == nil ? 0 : 1)
                .accessibilityHidden(gallery == nil)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    roomPill("All", for: .all)
                    if let galleries, !galleries.favorites.assets.isEmpty {
                        roomPill("Favorites", for: .favorites)
                    }
                    roomPill("People", for: .people)
                }
            }
            .scrollIndicators(.hidden)
            if room == .people {
                faces
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The People room's named faces, most photographed first. One can be picked at a time.
    private var faces: some View {
        let named = session.people.named
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                if named.isEmpty {
                    Text(session.people.isLoading ? "Loading people…" : "No named people yet")
                        .font(.footnote)
                        .foregroundStyle(Tokens.textSecondary)
                        .frame(minHeight: 44)
                }
                ForEach(named) { face in
                    let picked = person?.id == face.id
                    Button { pick(face) } label: {
                        VStack(spacing: 4) {
                            PersonAvatar(personId: face.id, size: 44)
                                .overlay {
                                    Circle().strokeBorder(picked ? AnyShapeStyle(LivePortraitGalleryStyle.gilt)
                                                                 : AnyShapeStyle(Color.white.opacity(0.18)),
                                                          lineWidth: picked ? 2.5 : 1)
                                }
                                .opacity(person == nil || picked ? 1 : 0.55)
                            Text(face.displayName)
                                .font(.caption2.weight(picked ? .semibold : .regular))
                                .foregroundStyle(picked ? .white : Tokens.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: 64)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(face.displayName)
                    .accessibilityHint(picked ? "Shows everyone again." : "Shows only Live Photos of \(face.displayName).")
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .task { await session.people.ensureLoaded() }
    }

    private func roomPill(_ title: LocalizedStringKey, for choice: Room) -> some View {
        Button { show(choice) } label: { pillLabel(title, selected: room == choice) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(room == choice ? .isSelected : [])
    }

    private func pillLabel(_ title: LocalizedStringKey, systemImage: String? = nil, selected: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(title)
            if let systemImage {
                Image(systemName: systemImage).font(.caption2.weight(.bold))
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 13)
        .frame(minHeight: 44)
        .liquidGlass(in: Capsule(), tint: selected ? Color(hex: 0xAE773D).opacity(0.6) : nil)
        .contentShape(Capsule())
    }

    private func show(_ choice: Room) {
        guard room != choice else { return }
        withAnimation(.easeInOut(duration: 0.24)) {
            hasChangedRoom = true
            if choice != .people { person = nil }
            room = choice
        }
    }

    /// Picks a face, or goes back to everyone when the picked face is tapped again.
    private func pick(_ face: PersonInfo) {
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.24)) {
            hasChangedRoom = true
            person = person?.id == face.id ? nil : face
        }
    }

    /// Step closer opens here, from the wall's one tap call site. To open the Viewer straight from the wall
    /// instead, replace `stepCloser(index, from: rect)` there with `router.openViewer(gallery.assets, at: index)`.
    private func stepCloser(_ index: Int, from rect: CGRect) {
        guard closer == nil else { return }
        Haptics.tap()
        closer = Closer(index: index, origin: rect)
    }

    /// Where a portrait's photo sits once the wall has scrolled it to the middle.
    private func centeredRect(_ index: Int, in gallery: LivePortraitGallery) -> CGRect {
        let rect = gallery.wall.zoomed(zoom, height: wallFrame.height).frames[index].rect
        return CGRect(x: wallFrame.midX - rect.width / 2, y: wallFrame.minY + rect.minY - wallState.scrollY,
                      width: rect.width, height: rect.height)
    }

    private func buildGalleries(_ request: BuildRequest) async {
        guard request.height >= 12 else { return }
        let library = session.library.assets
        let updated = await Task.detached {
            let portraits = Self.applying(request, to: LivePortraits.assets(in: .all, from: library))
            let height = CGFloat(request.height)
            return Galleries(all: LivePortraitGallery(assets: portraits, height: height),
                             favorites: LivePortraitGallery(assets: portraits.filter(\.isFavorite), height: height))
        }.value
        guard !Task.isCancelled else { return }
        galleries = updated
        buildRequest = request
        if updated.favorites.assets.isEmpty, room == .favorites { show(.all) }
    }

    /// Loads the picked person's photos, keeps the Live Photos and hangs them, off the main actor.
    private func loadPerson() async {
        guard let person, let request = buildRequest else { return }
        guard let photos = try? await session.people.assets(for: person.id), !Task.isCancelled else { return }
        let id = person.id
        let gallery = await Task.detached {
            let portraits = Self.applying(request, to: LivePortraits.assets(in: .person(id: id, assets: photos), from: []))
            return LivePortraitGallery(assets: portraits, height: CGFloat(request.height))
        }.value
        guard !Task.isCancelled, self.person?.id == id else { return }
        withAnimation(.easeInOut(duration: 0.24)) {
            personGallery = PersonGallery(id: id, gallery: gallery)
        }
    }

    /// The People room before a face is picked: every Live Photo with at least one named person, found with one
    /// search for any of them. If the search fails, the room shows everyone.
    private func loadNamed() async {
        guard room == .people, person == nil, let request = buildRequest else { return }
        await session.people.ensureLoaded()
        let named = session.people.named.map(\.id)
        let library = session.library.assets
        let found = try? await session.people.photoIDs(withAnyOf: named)
        guard !Task.isCancelled else { return }
        guard let found else {
            namedGallery = galleries?.all
            return
        }
        let gallery = await Task.detached {
            let portraits = Self.applying(request, to: LivePortraits.assets(in: .all, from: library)).filter { found.contains($0.id) }
            return LivePortraitGallery(assets: portraits, height: CGFloat(request.height))
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.24)) { namedGallery = gallery }
    }

    /// Leaves out photos removed in this session and applies favorites changed in this session.
    private nonisolated static func applying(_ request: BuildRequest, to portraits: [Asset]) -> [Asset] {
        portraits.compactMap { photo -> Asset? in
            guard !request.removed.contains(photo.id) else { return nil }
            var asset = photo
            asset.isFavorite = request.favorites[photo.id] ?? photo.isFavorite
            return asset
        }
    }
}

/// What the wall and its month strip tell each other, kept out of the page's own state so the page doesn't redraw
/// as the wall scrolls. The wall writes `rulerX` (only the strip reads it); the strip writes `scrubTarget` (only the
/// wall reads it). `scrollY` is read when Step closer flies back.
@Observable private final class WallState {
    var rulerX: CGFloat = 0
    var scrubTarget: ScrubTarget?
    @ObservationIgnored var scrollY: CGFloat = 0
}

/// Where the strip wants the wall: an unzoomed wall x to bring to the middle.
private struct ScrubTarget: Equatable {
    let id = UUID()
    let wallX: CGFloat
    let animated: Bool
}

/// The month strip in the bottom bar, following the wall.
private struct WallRuler: View {
    let map: LivePortraitScrubMap
    let state: WallState

    var body: some View {
        LivePortraitsRuler(map: map, rulerX: state.rulerX) { x, animated in
            state.scrubTarget = ScrubTarget(wallX: map.wallX(atRulerX: x), animated: animated)
        }
    }
}

private struct WallFocus: Equatable {
    let id = UUID()
    let assetID: String
}

private nonisolated struct LivePortraitGallery: Sendable {
    let assets: [Asset]
    let wall: LivePortraitWall
    /// How far a pinch can zoom in: a typical frame almost fills the wall's height.
    let maxZoom: CGFloat
    let scrub: LivePortraitScrubMap

    /// `assets` newest first, as the rooms give them. The wall hangs them oldest first, so time runs left to right
    /// like the ruler, and opens at the newest end.
    init(assets: [Asset], height: CGFloat) {
        let assets = Array(assets.reversed())
        self.assets = assets
        wall = LivePortraitWall.layout(assets: assets, height: height)
        maxZoom = wall.maxZoom(height: height)
        scrub = LivePortraitScrubMap(wall: wall, assets: assets)
    }
}

private struct LivePortraitGalleryWall: View {
    let gallery: LivePortraitGallery
    /// The gallery's wall at the current zoom. `gallery.wall` is the unzoomed hang.
    let wall: LivePortraitWall
    @Binding var zoom: CGFloat
    let state: WallState
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat
    /// The wall's top-leading corner in page coordinates, for Step closer's flight.
    let wallOrigin: CGPoint
    let initialAssetID: String?
    /// Scrolls the wall, without animation, so this portrait is in front.
    let focus: WallFocus?
    /// The portrait lifted into Step closer; its spot on the wall is left empty.
    let liftedID: String?
    /// True while Step closer is open: nothing on the wall wakes.
    let paused: Bool
    let video: VideoController
    /// The one place a frame's tap goes.
    let onStepCloser: (_ index: Int, _ photoRect: CGRect) -> Void

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var position = ScrollPosition()
    @State private var scrollX: CGFloat?
    @State private var scrolling = false
    @State private var jumpCount = 0
    @State private var awakeID: String?
    @State private var playingItem: AVPlayerItem?
    @State private var motionVisible = false
    @State private var scrollY: CGFloat = 0
    /// While a pinch (or a VoiceOver zoom step) plays, the wall scales as a picture; when it ends the wall is hung
    /// again at the new size.
    @State private var zooming = false
    @State private var visualScale: CGFloat = 1
    @State private var zoomAnchor = UnitPoint.center
    @State private var pinch: Pinch?
    /// When the last pinch ended: a frame's tap right after it is the fingers lifting, not a tap.
    @State private var pinchEnded = Date.distantPast

    private struct Pinch {
        let scale: CGFloat
        let scrollX: CGFloat
        let scrollY: CGFloat
        let anchor: CGPoint
    }

    private struct WakeRequest: Equatable {
        let id: String
        let videoID: String?
        let jumpCount: Int
    }

    private var leading: CGFloat { wall.centeringInsets(viewportWidth: viewportWidth).leading }
    private var contentWidth: CGFloat {
        let insets = wall.centeringInsets(viewportWidth: viewportWidth)
        return max(viewportWidth, insets.leading + wall.width + insets.trailing)
    }
    private var initialOffset: CGFloat {
        // With no portrait asked for, start at the newest end.
        (initialAssetID ?? gallery.assets.last?.id).flatMap { wall.scrollOffset(for: $0, viewportWidth: viewportWidth) } ?? 0
    }
    /// Zoomed in, the wall is taller than the viewport and scrolls up and down too.
    private var contentHeight: CGFloat { viewportHeight * max(1, wall.scale) }
    private var wallX: CGFloat { (scrollX ?? initialOffset) - leading }
    private var centerX: CGFloat { wallX + viewportWidth / 2 }
    private var wakeRequest: WakeRequest? {
        guard !scrolling, !zooming, !paused, scenePhase == .active, router.section == .home, router.viewer == nil,
              let index = wall.frontFrameIndex(at: centerX) else { return nil }
        let asset = gallery.assets[index]
        return WakeRequest(id: asset.id, videoID: reduceMotion ? nil : asset.livePhotoVideoId, jumpCount: jumpCount)
    }

    var body: some View {
        let maxOffset = contentWidth - viewportWidth
        let initialAnchor = UnitPoint(x: maxOffset > 0 ? initialOffset / maxOffset : 0, y: 0)
        // A zoom step out shows more of the wall before it is hung again, so draw wider while it plays.
        let spread: CGFloat = zooming ? 180 + viewportWidth : 180
        let renderMin = wallX - spread
        let renderMax = wallX + viewportWidth + spread
        let indices = wall.visibleFrameIndices(minX: renderMin, maxX: renderMax)
        let request = wakeRequest

        ZStack {
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(wall.plaques.filter { (renderMin...renderMax).contains($0.x) }, id: \.x) { plaque in
                        LivePortraitYearPlaque(year: plaque.year)
                            .scaleEffect(min(1, wall.scale))
                            .position(x: plaque.x + leading, y: wall.offsetY + viewportHeight * 0.43 * wall.scale)
                            .accessibilitySortPriority(-Double(plaque.x))
                    }
                    ForEach(indices, id: \.self) { index in
                        let frame = wall.frames[index]
                        let isAwake = awakeID == frame.assetID
                        LivePortraitGalleryFrame(
                            asset: gallery.assets[index], frame: frame, height: contentHeight,
                            awake: isAwake, dimmed: awakeID != nil && !isAwake, lifted: liftedID == frame.assetID,
                            showsLabel: wall.scale >= 0.75,
                            player: isAwake && playingItem != nil ? video.player : nil, motionVisible: motionVisible
                        ) {
                            guard pinch == nil, Date().timeIntervalSince(pinchEnded) > 0.4 else { return }
                            sleep()
                            onStepCloser(index, CGRect(x: wallOrigin.x + frame.rect.minX - wallX, y: wallOrigin.y + frame.rect.minY - scrollY,
                                                       width: frame.rect.width, height: frame.rect.height))
                        }
                        .id(frame.assetID)
                        .offset(x: frame.rect.minX + leading)
                        .accessibilitySortPriority(-Double(frame.rect.midX))
                    }
                }
                .frame(width: contentWidth, height: contentHeight)
                .scaleEffect(visualScale, anchor: zoomAnchor)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: awakeID)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: motionVisible)
            }
            .scrollDisabled(zooming)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Gallery wall")
            .accessibilityActions {
                if let scale = LivePortraitWall.nextZoom(from: wall.scale, max: gallery.maxZoom, zoomingIn: true) {
                    Button("Zoom in") { zoom(to: scale) }
                }
                if let scale = LivePortraitWall.nextZoom(from: wall.scale, max: gallery.maxZoom, zoomingIn: false) {
                    Button("Zoom out") { zoom(to: scale) }
                }
                if let next = wall.adjacentPlaque(at: centerX, forward: true) {
                    Button("Next year") { jump(to: next) }
                }
                if let previous = wall.adjacentPlaque(at: centerX, forward: false) {
                    Button("Previous year") { jump(to: previous) }
                }
            }
            .defaultScrollAnchor(initialAnchor, for: .initialOffset)
            .scrollPosition($position)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGPoint.self) { $0.visibleRect.origin } action: { _, origin in
                scrollX = origin.x
                scrollY = origin.y
                state.scrollY = origin.y
                followStrip(scrollX: origin.x)
            }
            .onScrollPhaseChange { _, phase in
                scrolling = phase != .idle
                if scrolling { sleep() }
            }
            .onChange(of: focus) { _, focus in
                guard let focus, let offset = wall.scrollOffset(for: focus.assetID, viewportWidth: viewportWidth) else { return }
                position.scrollTo(x: offset)
            }
            .onChange(of: request) { sleep() }
            .task(id: request) {
                if let request { await wake(request) }
            }
            .onChange(of: state.scrubTarget) { _, target in
                if let target { scrub(to: target) }
            }
            .onAppear { followStrip(scrollX: scrollX ?? initialOffset) }
            .onDisappear { sleep() }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(magnify)
    }

    /// Pinch out for bigger frames, until a typical one almost fills the wall; in for more of the wall. While the
    /// fingers move the wall scales as a picture around them; when they lift it is hung again at the new size.
    private var magnify: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02)
            .onChanged { value in
                let start = pinch ?? Pinch(scale: wall.scale, scrollX: scrollX ?? initialOffset, scrollY: scrollY,
                                           anchor: value.startLocation)
                if pinch == nil {
                    pinch = start
                    zooming = true
                    sleep()
                    zoomAnchor = UnitPoint(x: (start.scrollX + start.anchor.x) / contentWidth,
                                           y: (start.scrollY + start.anchor.y) / contentHeight)
                }
                let scale = min(max(start.scale * value.magnification, LivePortraitWall.minZoom), gallery.maxZoom)
                visualScale = scale / start.scale
            }
            .onEnded { _ in
                pinchEnded = Date()
                guard let start = pinch else { return }
                pinch = nil
                let scale = start.scale * visualScale
                if scale <= LivePortraitWall.minZoom + 0.001 || scale >= gallery.maxZoom - 0.001 { Haptics.tap() }
                commit(scale, from: start.scale, scrollX: start.scrollX, scrollY: start.scrollY, anchor: start.anchor)
            }
    }

    /// Slides the month strip to match the wall's middle.
    private func followStrip(scrollX: CGFloat) {
        let middle = (scrollX - leading + viewportWidth / 2) / wall.scale
        state.rulerX = gallery.scrub.rulerX(atWallX: middle)
    }

    /// Scrolls the wall so the strip's target is in the middle.
    private func scrub(to target: ScrubTarget) {
        let offset = target.wallX * wall.scale + leading - viewportWidth / 2
        let x = min(max(0, offset), max(0, contentWidth - viewportWidth))
        withAnimation(target.animated && !reduceMotion ? .easeOut(duration: 0.4) : nil) {
            position.scrollTo(x: x)
        }
    }

    /// A VoiceOver zoom step around the middle of the viewport, played like a pinch. Reduce Motion: straight there.
    private func zoom(to scale: CGFloat) {
        let from = wall.scale
        guard !zooming, scale != from, from > 0 else { return }
        sleep()
        let scrollX = scrollX ?? initialOffset
        let anchor = CGPoint(x: viewportWidth / 2, y: viewportHeight / 2)
        guard !reduceMotion else {
            return commit(scale, from: from, scrollX: scrollX, scrollY: scrollY, anchor: anchor)
        }
        zooming = true
        zoomAnchor = UnitPoint(x: (scrollX + anchor.x) / contentWidth, y: (scrollY + anchor.y) / contentHeight)
        withAnimation(.easeInOut(duration: 0.3)) {
            visualScale = scale / from
        } completion: {
            commit(scale, from: from, scrollX: scrollX, scrollY: scrollY, anchor: anchor)
        }
    }

    /// Hangs the wall again at `scale`, scrolled so the wall point under `anchor` stays where it was.
    private func commit(_ scale: CGFloat, from: CGFloat, scrollX: CGFloat, scrollY: CGFloat, anchor: CGPoint) {
        let x = gallery.wall.zoomScrollOffset(from: from, offset: scrollX, to: scale, anchorX: anchor.x, viewportWidth: viewportWidth)
        let y = LivePortraitWall.zoomScrollOffsetY(height: viewportHeight, from: from, offset: scrollY, to: scale, anchorY: anchor.y)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            zoom = scale
            position.scrollTo(x: x, y: y)
            visualScale = 1
            zooming = false
        }
    }

    private func jump(to plaque: LivePortraitWall.YearPlaque) {
        sleep()
        // Leave the plaque just before the center so the year actions step from its year.
        let offset = plaque.x + leading - viewportWidth / 2 + 1
        let target = min(max(0, offset), contentWidth - viewportWidth)
        // Restart the rest timer even if this jump leaves the same portrait nearest the center.
        jumpCount += 1
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) {
            position.scrollTo(x: target)
        }
    }

    private func wake(_ request: WakeRequest) async {
        do {
            try await Task.sleep(for: .milliseconds(400))
            guard request == wakeRequest else { return }
            awakeID = request.id
            guard let videoID = request.videoID else { return }
            let client = session.client
            let item = VideoPlayerFactory.item(for: client.videoURL(videoID), client: client)
            playingItem = item
            video.muted = true
            video.load(item)
            video.play()
            defer {
                if playingItem === item { stopMotion() }
            }

            // Keep the thumbnail visible until the motion starts, and time out a stalled load.
            for _ in 0..<80 {
                try await Task.sleep(for: .milliseconds(100))
                let time = item.currentTime().seconds
                let duration = item.duration.seconds
                if time > 0.05 { motionVisible = true }
                if item.status == .failed || (duration.isFinite && duration > 0 && time >= duration - 0.05) { break }
            }
        } catch {
            return
        }
    }

    private func stopMotion() {
        if let playingItem, video.player.currentItem === playingItem { video.stop() }
        playingItem = nil
        motionVisible = false
    }

    private func sleep() {
        awakeID = nil
        stopMotion()
    }
}

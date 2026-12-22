import AVFoundation
import SwiftUI

struct LivePortraitsView: View {
    let initialAssetID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var galleries: Galleries?
    @State private var room: Room = .all
    /// The face picked in the People room; nil shows everyone.
    @State private var person: PersonInfo?
    @State private var personGallery: PersonGallery?
    @State private var buildRequest: BuildRequest?
    @State private var hasChangedRoom = false
    @State private var yearJump: YearJump?
    @State private var focus: WallFocus?
    @State private var closer: Closer?
    @State private var closerLifted = false
    @State private var wallFrame: CGRect = .zero
    /// The wall's pinch zoom, kept while the page is open and across rooms.
    @State private var zoom = WallZoom()
    @State private var video = VideoController()

    private static let space = "livePortraits.page"

    private enum Room { case all, favorites, people }

    /// Which hang is on the wall. Opening the People room keeps everyone's hang until a face is picked.
    private enum WallKey: Hashable { case all, favorites, person(String) }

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

    private var wallKey: WallKey {
        switch room {
        case .all: .all
        case .favorites: .favorites
        case .people: person.map { .person($0.id) } ?? .all
        }
    }

    private var gallery: LivePortraitGallery? {
        switch wallKey {
        case .all: galleries?.all
        case .favorites: galleries?.favorites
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
                            Text(person.map { "No Live Photos of \($0.displayName) yet" } ?? "No Live Photos")
                                .font(.subheadline)
                                .foregroundStyle(Tokens.textSecondary)
                                .transition(.opacity)
                        } else {
                            LivePortraitGalleryWall(
                                gallery: gallery, wall: gallery.wall.zoomed(zoom.scale, offsetY: zoom.offsetY), zoom: $zoom,
                                viewportWidth: geometry.size.width, viewportHeight: geometry.size.height,
                                wallOrigin: wallFrame.origin,
                                initialAssetID: hasChangedRoom ? nil : initialAssetID, yearJump: yearJump, focus: focus,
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

            BackOrb(icon: SpellLore.emblem(.livePortraits))
                .padding(.leading, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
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

                    if let plaques = gallery?.wall.plaques, !plaques.isEmpty {
                        Menu {
                            ForEach(plaques, id: \.x) { plaque in
                                Button(String(plaque.year)) { yearJump = YearJump(plaque: plaque) }
                            }
                        } label: {
                            pillLabel("Years", systemImage: "chevron.down")
                        }
                        .menuOrder(.fixed)
                    }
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
            yearJump = nil
            if choice != .people { person = nil }
            room = choice
        }
    }

    /// Picks a face, or goes back to everyone when the picked face is tapped again.
    private func pick(_ face: PersonInfo) {
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.24)) {
            hasChangedRoom = true
            yearJump = nil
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
        let rect = gallery.wall.zoomed(zoom.scale, offsetY: zoom.offsetY).frames[index].rect
        return CGRect(x: wallFrame.midX - rect.width / 2, y: wallFrame.minY + rect.minY,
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

/// The wall's zoom and the frames' vertical move with it (see `LivePortraitWall.zoomed`).
private struct WallZoom: Equatable {
    var scale: CGFloat = 1
    var offsetY: CGFloat = 0
}

private struct WallFocus: Equatable {
    let id = UUID()
    let assetID: String
}

private nonisolated struct LivePortraitGallery: Sendable {
    let assets: [Asset]
    let wall: LivePortraitWall

    init(assets: [Asset], height: CGFloat) {
        self.assets = assets
        wall = LivePortraitWall.layout(assets: assets, height: height)
    }
}

private struct YearJump: Equatable {
    let id = UUID()
    let plaque: LivePortraitWall.YearPlaque
}

private struct LivePortraitGalleryWall: View {
    let gallery: LivePortraitGallery
    /// The gallery's wall at the current zoom. `gallery.wall` is the unzoomed hang.
    let wall: LivePortraitWall
    @Binding var zoom: WallZoom
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat
    /// The wall's top-leading corner in page coordinates, for Step closer's flight.
    let wallOrigin: CGPoint
    let initialAssetID: String?
    let yearJump: YearJump?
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
    @State private var pinch: Pinch?

    /// Where a pinch started: the zoom, the scroll offset and the fingers' midpoint in the viewport.
    private struct Pinch {
        let zoom: WallZoom
        let scrollOffset: CGFloat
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
        initialAssetID.flatMap { wall.scrollOffset(for: $0, viewportWidth: viewportWidth) } ?? 0
    }
    private var wallX: CGFloat { (scrollX ?? initialOffset) - leading }
    private var centerX: CGFloat { wallX + viewportWidth / 2 }
    private var wakeRequest: WakeRequest? {
        guard !scrolling, pinch == nil, !paused, scenePhase == .active, router.section == .home, router.viewer == nil,
              let index = wall.frontFrameIndex(at: centerX) else { return nil }
        let asset = gallery.assets[index]
        return WakeRequest(id: asset.id, videoID: reduceMotion ? nil : asset.livePhotoVideoId, jumpCount: jumpCount)
    }

    var body: some View {
        let maxOffset = contentWidth - viewportWidth
        let initialAnchor = UnitPoint(x: maxOffset > 0 ? initialOffset / maxOffset : 0, y: 0)
        let renderMin = wallX - 180
        let renderMax = wallX + viewportWidth + 180
        let indices = wall.visibleFrameIndices(minX: renderMin, maxX: renderMax)
        let request = wakeRequest

        ScrollView(.horizontal) {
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
                        asset: gallery.assets[index], frame: frame, height: viewportHeight,
                        awake: isAwake, dimmed: awakeID != nil && !isAwake, lifted: liftedID == frame.assetID,
                        showsLabel: wall.scale >= 0.75,
                        player: isAwake && playingItem != nil ? video.player : nil, motionVisible: motionVisible
                    ) {
                        sleep()
                        onStepCloser(index, CGRect(x: wallOrigin.x + frame.rect.minX - wallX, y: wallOrigin.y + frame.rect.minY,
                                                   width: frame.rect.width, height: frame.rect.height))
                    }
                    .id(frame.assetID)
                    .offset(x: frame.rect.minX + leading)
                    .accessibilitySortPriority(-Double(frame.rect.midX))
                }
            }
            .frame(width: contentWidth, height: viewportHeight)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: awakeID)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: motionVisible)
        }
        .scrollDisabled(pinch != nil)
        .simultaneousGesture(magnify)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Gallery wall")
        .accessibilityActions {
            if wall.scale < LivePortraitWall.zoomRange.upperBound {
                Button("Zoom in") { step(by: 1.25) }
            }
            if wall.scale > LivePortraitWall.zoomRange.lowerBound {
                Button("Zoom out") { step(by: 0.8) }
            }
            if let next = wall.adjacentPlaque(at: centerX, towardOlder: true) {
                Button("Next year") { jump(to: next) }
            }
            if let previous = wall.adjacentPlaque(at: centerX, towardOlder: false) {
                Button("Previous year") { jump(to: previous) }
            }
        }
        .defaultScrollAnchor(initialAnchor, for: .initialOffset)
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.minX } action: { _, x in
            scrollX = x
        }
        .onScrollPhaseChange { _, phase in
            scrolling = phase != .idle
            if scrolling { sleep() }
        }
        .onChange(of: yearJump) { _, jump in
            // The menu's plaque is from the unzoomed hang; jump to the same year on this one.
            if let jump, let plaque = wall.plaques.first(where: { $0.year == jump.plaque.year }) { self.jump(to: plaque) }
        }
        .onChange(of: focus) { _, focus in
            guard let focus, let offset = wall.scrollOffset(for: focus.assetID, viewportWidth: viewportWidth) else { return }
            position.scrollTo(x: offset)
        }
        .onChange(of: request) { sleep() }
        .task(id: request) {
            if let request { await wake(request) }
        }
        .onDisappear { sleep() }
    }

    /// Pinch in for smaller frames and more of the wall, out for bigger ones. The wall point between the fingers stays put.
    private var magnify: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let start = pinch ?? Pinch(zoom: zoom, scrollOffset: scrollX ?? initialOffset, anchor: value.startLocation)
                if pinch == nil {
                    pinch = start
                    sleep()
                }
                let range = LivePortraitWall.zoomRange
                let scale = min(max(start.zoom.scale * value.magnification, range.lowerBound), range.upperBound)
                apply(scale, from: start)
            }
            .onEnded { _ in
                if let pinch, zoom.scale != pinch.zoom.scale,
                   zoom.scale == LivePortraitWall.zoomRange.lowerBound || zoom.scale == LivePortraitWall.zoomRange.upperBound {
                    Haptics.tap()
                }
                pinch = nil
            }
    }

    /// Zooms by a step around the viewport's center (VoiceOver's zoom actions).
    private func step(by factor: CGFloat) {
        let range = LivePortraitWall.zoomRange
        let scale = min(max(zoom.scale * factor, range.lowerBound), range.upperBound)
        let start = Pinch(zoom: zoom, scrollOffset: scrollX ?? initialOffset,
                          anchor: CGPoint(x: viewportWidth / 2, y: viewportHeight / 2))
        sleep()
        apply(scale, from: start)
    }

    private func apply(_ scale: CGFloat, from start: Pinch) {
        let x = gallery.wall.zoomScrollOffset(from: start.zoom.scale, offset: start.scrollOffset, to: scale,
                                              anchorX: start.anchor.x, viewportWidth: viewportWidth)
        let y = LivePortraitWall.zoomOffsetY(height: viewportHeight, anchorY: start.anchor.y,
                                             from: start.zoom.scale, offsetY: start.zoom.offsetY, to: scale)
        zoom = WallZoom(scale: scale, offsetY: y)
        position.scrollTo(x: x)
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

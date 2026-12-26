import AVFoundation
import SwiftUI

struct LivePortraitsView: View {
    let initialAssetID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stackSection) private var stackSection
    @State private var galleries: Galleries?
    @State private var room: Room = .all
    /// The face picked in the People room; nil shows every Live Photo with a named person.
    @State private var person: PersonInfo?
    @State private var personGallery: PersonGallery?
    @State private var namedGallery: LivePortraitGallery?
    @State private var buildRequest: BuildRequest?
    @State private var hasChangedRoom = false
    @State private var focus: GalleryWallFocus?
    @State private var closer: Closer?
    @State private var closerLifted = false
    @State private var wallFrame: CGRect = .zero
    /// The wall's pinch zoom, kept while the page is open and across rooms.
    @State private var zoom: CGFloat = 1
    /// What the wall and its month strip tell each other (see `GalleryWallState`).
    @State private var wallState = GalleryWallState()
    @State private var video = VideoController()
    @State private var flightAnchor = PhotoFlightAnchor()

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
                let request = BuildRequest(
                    height: Int(geometry.size.height.rounded()), revision: session.library.revision,
                    removed: session.actions.removedIDs, favorites: session.actions.favoriteOverrides)
                ZStack {
                    if let gallery {
                        if gallery.assets.isEmpty {
                            Text(
                                person.map { "No Live Photos of \($0.displayName) yet" }
                                    ?? (room == .people ? "No Live Photos of named people yet" : "No Live Photos")
                            )
                            .font(.subheadline)
                            .foregroundStyle(Tokens.textSecondary)
                            .transition(.opacity)
                        } else {
                            LivePortraitGalleryWall(
                                layout: gallery.wall, maxZoom: gallery.maxZoom, zoom: $zoom,
                                state: wallState, viewport: geometry.size, wallOrigin: wallFrame.origin,
                                initialAssetID: hasChangedRoom ? nil : initialAssetID, focus: focus,
                                liftedID: closer.flatMap {
                                    gallery.assets.indices.contains($0.index) ? gallery.assets[$0.index].id : nil
                                },
                                emptyID: router.tilePhotoAway,
                                playback: .init(
                                    video: video,
                                    isEnabled: closer == nil && router.section == (stackSection ?? .home)
                                        && router.viewer == nil
                                ) { videoID in
                                    let client = session.client
                                    return VideoPlayerFactory.item(for: client.videoURL(videoID), client: client)
                                },
                                frameContent: { index in
                                    let asset = gallery.assets[index]
                                    let label = LivePortraits.label(for: asset)
                                    return .init(
                                        asset: asset, label: label,
                                        accessibilityLabel:
                                            "\(label.replacingOccurrences(of: " · ", with: ", ")), Live Photo")
                                },
                                onTap: stepCloser
                            ) { _ in
                                Color.clear
                            }
                            .id(wallKey)
                            .transition(.opacity)
                        }
                    } else {
                        ProgressView().accessibilityLabel("Loading Live portraits")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(Self.space))
                } action: {
                    wallFrame = $0
                }
                .task(id: request) { await buildGalleries(request) }
            }

            HStack(spacing: 8) {
                BackOrb(icon: SpellLore.emblem(.livePortraits), action: backAction)
                if let gallery, !gallery.assets.isEmpty {
                    LivePortraitsRuler(map: gallery.scrub, state: wallState)
                        .id(wallKey)
                } else {
                    Spacer(minLength: 0)
                }
                TimelineOrb(label: "All photos") { openAllPhotos() }
                    .disabled(gallery?.assets.isEmpty != false)
                    .opacity(gallery?.assets.isEmpty != false ? 0.45 : 1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(
                    colors: [Color(hex: 0x1E130E), Color(hex: 0x100A08)],
                    startPoint: .top, endPoint: .bottom
                )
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
            RadialGradient(
                colors: [Color(hex: 0x523523), Color(hex: 0x2B1C15), Color(hex: 0x150D0A)],
                center: .top, startRadius: 20, endRadius: 690
            )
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
                        focus = GalleryWallFocus(assetID: gallery.assets[next].id)
                    },
                    onOpen: { router.openViewer(gallery.assets, at: min(closer.index, gallery.assets.count - 1)) },
                    onAllPhotos: { flyToAllPhotos($0, from: $1) },
                    onClosed: { self.closer = nil }
                )
                .transition(.identity)
            }
        }
        .background { PhotoFlightAnchorView(anchor: flightAnchor) }
        .onAppear(perform: meetFlight)
        .debugFlight { openAllPhotos() }
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .task(id: PersonLoadKey(personID: person?.id, request: buildRequest)) { await loadPerson() }
        .task(
            id: NamedLoadKey(
                active: room == .people && person == nil, request: buildRequest,
                named: session.people.named.map(\.id))
        ) { await loadNamed() }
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
                    Button {
                        pick(face)
                    } label: {
                        VStack(spacing: 4) {
                            PersonAvatar(personId: face.id, size: 44)
                                .overlay {
                                    Circle().strokeBorder(
                                        picked
                                            ? AnyShapeStyle(LivePortraitGalleryStyle.gilt)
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
                    .accessibilityHint(
                        picked ? "Shows everyone again." : "Shows only Live Photos of \(face.displayName)."
                    )
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .task { await session.people.ensureLoaded() }
    }

    private func roomPill(_ title: LocalizedStringKey, for choice: Room) -> some View {
        Button {
            show(choice)
        } label: {
            pillLabel(title, selected: room == choice)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(room == choice ? .isSelected : [])
    }

    private func pillLabel(_ title: LocalizedStringKey, systemImage: String? = nil, selected: Bool = false) -> some View
    {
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

    /// Opens Step closer from a frame's photo rect in page coordinates.
    private func stepCloser(_ index: Int, from rect: CGRect) {
        guard closer == nil else { return }
        Haptics.tap()
        closer = Closer(index: index, origin: rect)
    }

    /// Where a portrait's photo sits once the wall has scrolled it to the middle.
    private func centeredRect(_ index: Int, in gallery: LivePortraitGallery) -> CGRect {
        let rect = gallery.wall.zoomed(zoom, height: wallFrame.height).frames[index].rect
        return CGRect(
            x: wallFrame.midX - rect.width / 2, y: wallFrame.minY + rect.minY - wallState.scrollY,
            width: rect.width, height: rect.height)
    }

    /// The portrait in the spotlight leaves its frame and flies into its tile.
    private func openAllPhotos() {
        guard let gallery, let index = gallery.wall.frontFrameIndex(at: wallState.centerX) else { return }
        flyToAllPhotos(gallery.assets[index], from: rectOnPage(index, in: gallery), border: Self.giltBorder)
    }

    /// The gilt border stays on the wall when a photo leaves its frame.
    private static let giltBorder: CGFloat = 6

    /// Where a portrait's frame is now, in page coordinates.
    private func rectOnPage(_ index: Int, in gallery: LivePortraitGallery) -> CGRect {
        let wall = gallery.wall.zoomed(zoom, height: wallFrame.height)
        let rect = wall.frames[index].rect
        return CGRect(
            x: wallFrame.midX + rect.minX - wallState.centerX * wall.scale,
            y: wallFrame.minY + rect.minY - wallState.scrollY, width: rect.width, height: rect.height)
    }

    /// The Home tile's portrait is on its way here.
    private func meetFlight() {
        guard let flight = router.tileFlight else { return }
        flightAnchor.cornerRadius = 1
        flightAnchor.refresh = { aimFlight(at: initialAssetID) }
        flight.arrive(at: flightAnchor)
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home else { return nil }
        return { backToTile() }
    }

    /// The portrait in the spotlight leaves its frame and returns into the Home tile.
    private func backToTile() {
        flightAnchor.cornerRadius = 1
        flightAnchor.pose = nil
        if closer == nil, let gallery, let index = gallery.wall.frontFrameIndex(at: wallState.centerX) {
            aimFlight(at: gallery.assets[index].id)
        }
        router.leave(.livePortraits, from: flightAnchor, reduceMotion: reduceMotion)
    }

    /// Says where a portrait's photo is, for the flight from or to the Home tile. Not before the wall stands.
    private func aimFlight(at assetID: String?) {
        guard let gallery, wallState.projection != nil, wallFrame.height > 1,
            let index = gallery.assets.firstIndex(where: { $0.id == assetID }),
            let image = session.pipeline.cached(gallery.assets[index].id, .preview)
                ?? session.pipeline.cached(gallery.assets[index].id, .thumbnail)
        else { return }
        let rect = rectOnPage(index, in: gallery)
        flightAnchor.pose = PhotoFlightPose(
            assetID: gallery.assets[index].id, image: image,
            frame: SpinProjector.fillRect(image: image.size, in: rect),
            opening: rect.insetBy(dx: Self.giltBorder, dy: Self.giltBorder).intersection(wallFrame))
    }

    /// `rect` is where the photo is drawn, in page coordinates.
    private func flyToAllPhotos(_ asset: Asset, from rect: CGRect, border: CGFloat = 0) {
        Haptics.tick()
        flightAnchor.pose = nil
        if let image = session.pipeline.cached(asset.id, .preview) ?? session.pipeline.cached(asset.id, .thumbnail) {
            var opening = rect.insetBy(dx: border, dy: border)
            if closer == nil { opening = opening.intersection(wallFrame) }
            flightAnchor.pose = PhotoFlightPose(
                assetID: asset.id, image: image,
                frame: SpinProjector.fillRect(image: image.size, in: rect), opening: opening)
        }
        router.flyToAllPhotos(
            asset, from: flightAnchor, cornerRadius: 1, leaving: .color(Color(hex: 0x1E130E)),
            timeline: session.timeline, reduceMotion: reduceMotion)
    }

    private func buildGalleries(_ request: BuildRequest) async {
        guard request.height >= 12 else { return }
        let library = session.library.assets
        let updated = await Task.detached {
            let portraits = Self.applying(request, to: LivePortraits.assets(in: .all, from: library))
            let height = CGFloat(request.height)
            return Galleries(
                all: LivePortraitGallery(assets: portraits, height: height),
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
            let portraits = Self.applying(
                request, to: LivePortraits.assets(in: .person(id: id, assets: photos), from: []))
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
            let portraits = Self.applying(request, to: LivePortraits.assets(in: .all, from: library)).filter {
                found.contains($0.id)
            }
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

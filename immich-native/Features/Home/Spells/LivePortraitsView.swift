import AVFoundation
import SwiftUI

struct LivePortraitsView: View {
    let initialAssetID: String?

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var galleries: Galleries?
    @State private var room: Room = .all
    @State private var hasChangedRoom = false
    @State private var yearJump: YearJump?
    @State private var video = VideoController()

    private enum Room { case all, favorites }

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

    private var gallery: LivePortraitGallery? {
        room == .all ? galleries?.all : galleries?.favorites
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
                            Text("No Live Photos").foregroundStyle(Tokens.textSecondary)
                        } else {
                            LivePortraitGalleryWall(
                                gallery: gallery, viewportWidth: geometry.size.width, viewportHeight: geometry.size.height,
                                initialAssetID: hasChangedRoom ? nil : initialAssetID, yearJump: yearJump, video: video
                            )
                            .id(room)
                            .transition(.opacity)
                        }
                    } else {
                        ProgressView().accessibilityLabel("Loading Live portraits")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .background {
            RadialGradient(colors: [Color(hex: 0x523523), Color(hex: 0x2B1C15), Color(hex: 0x150D0A)],
                           center: .top, startRadius: 20, endRadius: 690)
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Live portraits").titleStyle(48, casing: nil)
                .accessibilityAddTraits(.isHeader)
            let count = gallery?.assets.count ?? 0
            Text(count == 1 ? "1 portrait · newest first" : "\(count) portraits · newest first")
                .font(.subheadline)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .opacity(gallery == nil ? 0 : 1)
                .accessibilityHidden(gallery == nil)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    roomPill("All", for: .all)
                    if let galleries, !galleries.favorites.assets.isEmpty {
                        roomPill("Favorites", for: .favorites)
                    }
                    Button {} label: { pillLabel("People") }
                        .buttonStyle(.plain)
                        .disabled(true)
                        .opacity(0.45)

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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            room = choice
        }
    }

    private func buildGalleries(_ request: BuildRequest) async {
        guard request.height >= 12 else { return }
        let library = session.library.assets
        let updated = await Task.detached {
            let portraits = LivePortraits.assets(in: .all, from: library)
                .compactMap { photo -> Asset? in
                    guard !request.removed.contains(photo.id) else { return nil }
                    var asset = photo
                    asset.isFavorite = request.favorites[photo.id] ?? photo.isFavorite
                    return asset
                }
            let height = CGFloat(request.height)
            return Galleries(all: LivePortraitGallery(assets: portraits, height: height),
                             favorites: LivePortraitGallery(assets: portraits.filter(\.isFavorite), height: height))
        }.value
        guard !Task.isCancelled else { return }
        galleries = updated
        if updated.favorites.assets.isEmpty { show(.all) }
    }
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
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat
    let initialAssetID: String?
    let yearJump: YearJump?
    let video: VideoController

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

    private struct WakeRequest: Equatable {
        let id: String
        let videoID: String?
        let jumpCount: Int
    }

    private var wall: LivePortraitWall { gallery.wall }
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
        guard !scrolling, scenePhase == .active, router.section == .home, router.viewer == nil,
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
                        .position(x: plaque.x + leading, y: viewportHeight * 0.43)
                        .accessibilitySortPriority(-Double(plaque.x))
                }
                ForEach(indices, id: \.self) { index in
                    let frame = wall.frames[index]
                    let isAwake = awakeID == frame.assetID
                    LivePortraitGalleryFrame(
                        asset: gallery.assets[index], frame: frame, height: viewportHeight,
                        awake: isAwake, dimmed: awakeID != nil && !isAwake,
                        player: isAwake && playingItem != nil ? video.player : nil, motionVisible: motionVisible
                    ) {
                        sleep()
                        router.openViewer(gallery.assets, at: index)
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Gallery wall")
        .accessibilityActions {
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
            if let jump { self.jump(to: jump.plaque) }
        }
        .onChange(of: request) { sleep() }
        .task(id: request) {
            if let request { await wake(request) }
        }
        .onDisappear { sleep() }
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

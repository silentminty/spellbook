import SwiftUI
import AVFoundation
import CoreMedia

/// Live portraits. On the Bento Home: today's portrait behind a lenticular plate that turns with the phone's tilt
/// and shows the moment for it. In Book, Sky and Reading: up to four Live Photos hung in gilt frames on a dark warm
/// wall, each frame in its photo's shape; every few seconds one plays its motion once, muted, and settles.
/// Nothing moves under Reduce Motion, while the card is off screen, or while the Viewer is open.
struct LivePortraitsCard: View {
    let size: SpellTileSize
    /// Every Live Photo, newest first. The first few are hung on the card.
    let photos: [Asset]
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.spellBookArt) private var bookArt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.spellTileHeight) private var heightOverride
    @State private var video = VideoController()
    @State private var playing: Int?
    @State private var onScreen = false
    /// True once the motion has produced frames, so the still shows until then.
    @State private var motionShown = false
    @State private var driver = LenticularDriver()
    @State private var plateFrames: (id: String, images: [UIImage])?

    /// Where each frame hangs: its center (`dx` in from the trailing edge, `cy` down from the top) and
    /// the photo's area and longest side.
    private struct Slot { let dx: CGFloat; let cy: CGFloat; let area: Double; let maxSide: Double }
    /// Large: the mockup's four frames, laid out for a 350 pt wide card.
    private static let largeSlots = [
        Slot(dx: 156, cy: 76, area: 5200, maxSide: 84),
        Slot(dx: 60, cy: 58, area: 5200, maxSide: 72),
        Slot(dx: 68, cy: 145, area: 4000, maxSide: 64),
        Slot(dx: 151, cy: 160, area: 2800, maxSide: 56),
    ]
    /// Wide: three frames beside the title.
    private static let wideSlots = [
        Slot(dx: 96, cy: 56, area: 3000, maxSide: 62),
        Slot(dx: 38, cy: 44, area: 2200, maxSide: 52),
        Slot(dx: 152, cy: 48, area: 1800, maxSide: 50),
    ]
    /// Small: two frames under the title.
    private static let smallSlots = [
        Slot(dx: 96, cy: 122, area: 2000, maxSide: 54),
        Slot(dx: 42, cy: 118, area: 1600, maxSide: 46),
    ]
    private var slots: [Slot] {
        switch size {
        case .large: Self.largeSlots
        case .wide: Self.wideSlots
        case .small: Self.smallSlots
        }
    }
    /// Seconds between one frame starting to play and the next.
    private static let interval = 8.0

    private var hung: [Asset] { Array(photos.prefix(slots.count)) }

    private struct PlayKey: Equatable { let go: Bool; let ids: [String] }
    private struct PlateKey: Equatable { let id: String?; let go: Bool }

    var body: some View {
        if bookArt { wallCard } else { plateCard }
    }

    // MARK: Bento: the lenticular plate

    /// Whether the plate turns: on screen, app active, Viewer closed, Reduce Motion off.
    private var plateRuns: Bool { onScreen && scenePhase == .active && router.viewer == nil && !reduceMotion }

    private var plateCard: some View {
        let portrait = todaysPortrait()
        return Button {
            SpellCaster.openLivePortraits(assetID: portrait?.id, router: router)
        } label: {
            SpellCardShell(size: size, glass: size != .small || portrait == nil) {
                GeometryReader { g in
                    plateLayout(portrait, in: g.size)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plateLabel(portrait))
        .accessibilityHint("Opens the gallery wall with this portrait in front.")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.4) { onScreen = $0 }
        .onDisappear { onScreen = false }
        .task(id: plateRuns) {
            if plateRuns { await driver.run() }
        }
        .task(id: PlateKey(id: portrait?.id, go: onScreen && !reduceMotion)) {
            guard onScreen, !reduceMotion, let portrait, plateFrames?.id != portrait.id else { return }
            if let images = await LenticularFrames.load(portrait, client: session.client) {
                plateFrames = (portrait.id, images)
            }
        }
    }

    private func plateLabel(_ portrait: Asset?) -> String {
        guard let portrait else { return "\(size.labelPrefix)Live portraits" }
        let label = LivePortraits.label(for: portrait).replacingOccurrences(of: " · ", with: ", ")
        return "\(size.labelPrefix)Live portraits: \(label)"
    }

    @ViewBuilder
    private func plateLayout(_ portrait: Asset?, in box: CGSize) -> some View {
        let frames = portrait.flatMap { p in plateFrames?.id == p.id ? plateFrames?.images : LenticularFrames.cached(p.id) }
        switch size {
        case .large:
            // The plate trailing, the title bottom-leading, like Years ago today's large tile.
            let photo = Self.fit(portrait?.ratio, maxWidth: box.width * 0.44, maxHeight: box.height - 40)
            HStack(alignment: .bottom, spacing: 12) {
                titleBlock(portrait, titleFont: .title3)
                Spacer(minLength: 0)
                if let portrait {
                    LenticularPlate(asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview)
                }
            }
            .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 15)
            .frame(width: box.width, height: box.height, alignment: .bottom)
        case .wide:
            // The Bento makes this tile tall (see `SpellID.wideTileHeight`), so the plate is big enough to see.
            let photo = Self.fit(portrait?.ratio, maxWidth: box.width * 0.5, maxHeight: box.height - 40)
            HStack(spacing: 12) {
                titleBlock(portrait, titleFont: .headline)
                Spacer(minLength: 0)
                if let portrait {
                    LenticularPlate(asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview)
                }
            }
            .padding(.leading, 18).padding(.trailing, 14)
            .frame(width: box.width, height: box.height)
        case .small:
            // The photo is the tile.
            let photo = Self.fill(portrait?.ratio, box)
            ZStack(alignment: .bottomLeading) {
                if let portrait {
                    LenticularPlate(asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview, framed: false)
                        // Faces are more often in the upper half.
                        .offset(y: (photo.height - box.height) * 0.2)
                        .frame(width: box.width, height: box.height)
                }
                SpellPhotoShade()
                titleBlock(portrait, titleFont: .subheadline)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                    .padding(.horizontal, 14).padding(.bottom, 12)
            }
            .frame(width: box.width, height: box.height)
            .clipped()
        }
    }

    /// The smallest size of the photo that covers the tile.
    private static func fill(_ ratio: Double?, _ box: CGSize) -> CGSize {
        let r = min(max(ratio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0.75, 0.5), 2)
        let width = max(box.width, box.height * r)
        return CGSize(width: width, height: width / r)
    }

    /// The Bento's title block: the spell's icon before the portrait's place and month (or the count), then the title.
    private func titleBlock(_ portrait: Asset?, titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(portrait.map { LivePortraits.label(for: $0) } ?? "\(photos.count.formatted()) Live Photos")
            } icon: {
                Image(systemName: SpellLore.emblem(.livePortraits))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            Text("Live portraits").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    /// The plate's photo size for a photo's shape (kept between a tall and a wide portrait), as large as fits.
    private static func fit(_ ratio: Double?, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        let r = min(max(ratio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0.75, 0.7), 1.3)
        var height = max(20, maxHeight)
        var width = height * r
        if width > maxWidth {
            width = max(20, maxWidth)
            height = width / r
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    // MARK: Book, Sky and Reading: the wall

    private var wallCard: some View {
        Button {
            SpellCaster.openLivePortraits(router: router)
        } label: {
            ZStack(alignment: .topLeading) {
                RadialGradient(colors: [Color(hex: 0x4A3220), Color(hex: 0x22170F), Color(hex: 0x110B07)],
                               center: UnitPoint(x: 0.7, y: 0), startRadius: 0, endRadius: 330)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Live portraits").font((size == .small ? Font.subheadline : .title3).weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(size == .small ? "Now and then one moves." : "Your Live Photos, hung on the wall. Now and then one moves.")
                        .font(.footnote).foregroundStyle(Tokens.textSecondary)
                        .lineLimit(size == .large ? nil : (size == .wide ? 3 : 2))
                }
                .frame(width: size == .small ? nil : 128, alignment: .leading)
                .padding(size == .small ? 14 : 18)
                .padding(.top, size.chipClearance)
                GeometryReader { g in
                    ForEach(Array(hung.enumerated()), id: \.element.id) { i, a in
                        let s = slots[i]
                        frame(a, index: i, slot: s)
                            .position(x: g.size.width - s.dx, y: s.cy)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: heightOverride ?? size.height)
            .spellHeroChip(size)
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size.radius, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Live portraits: \(photos.count) Live \(photos.count == 1 ? "Photo" : "Photos")")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.4) { onScreen = $0 }
        .onDisappear { onScreen = false }
        .task(id: PlayKey(go: onScreen && scenePhase == .active && !reduceMotion && router.viewer == nil, ids: hung.map(\.id))) { await cycle() }
    }

    private func todaysPortrait() -> Asset? {
        let actions = session.actions
        let visible = photos.compactMap { photo -> Asset? in
            guard !actions.removedIDs.contains(photo.id) else { return nil }
            var asset = photo
            asset.isFavorite = actions.isFavorite(photo)
            return asset
        }
        return LivePortraits.todaysPortrait(liveAssets: visible, today: SpellDeckView.today())
    }

    private func frame(_ a: Asset, index i: Int, slot s: Slot) -> some View {
        let photo = Spells.portraitSize(ratio: a.ratio, area: s.area, maxSide: s.maxSide)
        let active = playing == i
        return ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: Color(hex: 0xF3D48A), location: 0), .init(color: Color(hex: 0xA8792E), location: 0.45),
                                             .init(color: Color(hex: 0xE6C070), location: 0.7), .init(color: Color(hex: 0x7A5520), location: 1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            ZStack {
                AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                if active {
                    PlayerLayerView(player: video.player, gravity: .resizeAspectFill)
                        .opacity(motionShown ? 1 : 0)
                        .animation(.easeInOut(duration: 0.25), value: motionShown)
                }
            }
            .frame(width: photo.width, height: photo.height)
            .clipped()
            .overlay(Rectangle().strokeBorder(Color.black.opacity(0.35), lineWidth: 2))
            .overlay(alignment: .bottomTrailing) {
                if active {
                    Image(systemName: "play.fill").font(.system(size: 8)).foregroundStyle(.white)
                        .frame(width: 18, height: 18).background(Color.black.opacity(0.5), in: Circle())
                        .padding(5)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: photo.width + 10, height: photo.height + 10)
        .shadow(color: Color(hex: 0xF3D48A).opacity(active ? 0.75 : 0), radius: 14)
        .shadow(color: .black.opacity(0.6), radius: 9, y: 10)
        .animation(.easeInOut(duration: 0.4), value: active)
        .bob(amplitude: 2, period: 5, phase: Double(i) * 0.4)
    }

    /// Plays each hung Live Photo's motion once, one after another, `interval` seconds apart. Runs
    /// until canceled (the card leaving the screen, the app going to the background, ...).
    private func cycle() async {
        defer { playing = nil; motionShown = false; video.stop() }
        guard onScreen, scenePhase == .active, !reduceMotion, router.viewer == nil, !hung.isEmpty else { return }
        var next = 0
        try? await Task.sleep(for: .seconds(3))
        while !Task.isCancelled {
            await playOnce(hung[next % hung.count], index: next % hung.count)
            next += 1
            try? await Task.sleep(for: .seconds(Self.interval))
        }
    }

    private func playOnce(_ a: Asset, index: Int) async {
        guard let videoId = a.livePhotoVideoId else { return }
        video.muted = true
        video.load(VideoPlayerFactory.item(for: session.client.videoURL(videoId), client: session.client))
        playing = index
        video.play()
        // Show the motion once it has frames, and settle when it reaches its end (a Live Photo is
        // a few seconds long). Give up after about 8 s if it never loads.
        let item = video.player.currentItem
        for _ in 0..<80 where !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            guard let item else { break }
            let now = item.currentTime().seconds, length = item.duration.seconds
            if now > 0.05 { motionShown = true }
            if length.isFinite, length > 0, now >= length - 0.05 { break }
        }
        motionShown = false
        try? await Task.sleep(for: .milliseconds(300))
        video.pause()
        playing = nil
    }
}

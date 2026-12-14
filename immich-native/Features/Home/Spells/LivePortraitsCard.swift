import SwiftUI
import AVFoundation
import CoreMedia

/// Live portraits: up to four Live Photos hung in gilt frames on a dark warm wall, each frame in its
/// photo's shape. Every few seconds one plays its motion once, muted, and settles. Nothing plays
/// under Reduce Motion, while the card is off screen, or while the Viewer is open.
struct LivePortraitsCard: View {
    /// Every Live Photo, newest first. The first few are hung; the Viewer opens over all of them.
    let photos: [Asset]
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var video = VideoController()
    @State private var playing: Int?
    @State private var onScreen = false
    /// True once the motion has produced frames, so the still shows until then.
    @State private var motionShown = false

    /// Where each frame hangs in the mockup's 350 pt wide card (centre, and the photo's area and longest side).
    private struct Slot { let cx: CGFloat; let cy: CGFloat; let area: Double; let maxSide: Double }
    private static let slots = [
        Slot(cx: 194, cy: 69, area: 5200, maxSide: 84),
        Slot(cx: 290, cy: 51, area: 5200, maxSide: 72),
        Slot(cx: 282, cy: 138, area: 4000, maxSide: 64),
        Slot(cx: 199, cy: 153, area: 2800, maxSide: 56),
    ]
    private static let cardWidth: CGFloat = 350
    /// Seconds between one frame starting to play and the next.
    private static let interval = 8.0

    private var hung: [Asset] { Array(photos.prefix(Self.slots.count)) }

    private struct PlayKey: Equatable { let go: Bool; let ids: [String] }

    var body: some View {
        Button {
            Haptics.tap()
            router.openViewer(photos, at: 0)
        } label: {
            ZStack(alignment: .topLeading) {
                RadialGradient(colors: [Color(hex: 0x4A3220), Color(hex: 0x22170F), Color(hex: 0x110B07)],
                               center: UnitPoint(x: 0.7, y: 0), startRadius: 0, endRadius: 330)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Live portraits").font(.title3.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                    Text("Your Live Photos, hung on the wall. Now and then one moves.").font(.footnote).foregroundStyle(Tokens.textSecondary)
                }
                .frame(width: 128, alignment: .leading)
                .padding(18)
                GeometryReader { g in
                    ForEach(Array(hung.enumerated()), id: \.element.id) { i, a in
                        let s = Self.slots[i]
                        frame(a, index: i, slot: s)
                            .position(x: g.size.width - Self.cardWidth + s.cx, y: s.cy)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live portraits: \(photos.count) Live \(photos.count == 1 ? "Photo" : "Photos")")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.4) { onScreen = $0 }
        .onDisappear { onScreen = false }
        .task(id: PlayKey(go: onScreen && scenePhase == .active && !reduceMotion && router.viewer == nil, ids: hung.map(\.id))) { await cycle() }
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
    /// until cancelled (the card leaving the screen, the app going to the background, ...).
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

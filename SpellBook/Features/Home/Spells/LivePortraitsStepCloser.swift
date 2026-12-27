import AVFoundation
import SwiftUI

/// Step closer: a portrait lifted off the gallery wall and shown large, still in its gilt frame, with the full
/// date on its museum label. It flies out of its spot on the wall and back into it when closed (a crossfade under
/// Reduce Motion). On arrival its motion plays once, muted; touch and hold plays it with sound. Swipes move along
/// the wall; Open shows the Viewer.
struct LivePortraitsStepCloser: View {
    /// The current room's portraits, in wall order.
    let assets: [Asset]
    @Binding var index: Int
    /// Where the current portrait's photo sits on the wall, in this view's coordinates. The flight starts and ends here.
    let origin: CGRect
    /// True once the portrait has flown out of the wall. The page dims and blurs the wall while it is.
    @Binding var lifted: Bool
    let video: VideoController
    /// The portrait changed by a swipe or an action, so the wall can scroll behind it.
    let onMove: (Int) -> Void
    let onOpen: () -> Void
    /// Opens All photos on the portrait, given where its photo is on the page.
    let onAllPhotos: (Asset, CGRect) -> Void
    /// The portrait is back on the wall (or faded out).
    let onClosed: () -> Void

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var drag: CGSize = .zero
    @State private var direction: CGFloat = 1
    @State private var item: AVPlayerItem?
    @State private var playing: Play?
    @State private var holdStarted = false
    @GestureState private var holding = false
    /// The Viewer's Live playback setting; the arrival play follows it.
    @AppStorage(LivePlaybackPreference.key) private var livePlayback = true

    private enum Play { case arrival, hold }

    private static let flight = Animation.spring(response: 0.48, dampingFraction: 0.86)

    private var asset: Asset { assets[min(max(index, 0), assets.count - 1)] }
    private var motionShown: Bool { playing != nil && video.isPlaying && video.progress > 0.02 }

    var body: some View {
        GeometryReader { geometry in
            let page = geometry.size
            let target = LivePortraits.stepCloserRect(ratio: asset.ratio, page: page)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(lifted ? 0.42 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .accessibilityHidden(true)

                portrait(target: target, page: page)
                    .id(asset.id)
                    .transition(slide(page: page))

                controls(target: target)
                    .opacity(lifted ? 1 : 0)
            }
            .frame(width: page.width, height: page.height)
        }
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.flight) { lifted = true }
        }
        .onChange(of: holding) { _, held in
            if held {
                holdStarted = true
                play(.hold)
            } else {
                if playing == .hold { stopMotion() }
                // The swipe that ends with this hold must not count as a swipe.
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    holdStarted = false
                }
            }
        }
        .onChange(of: index) {
            stopMotion(); item = nil
        }
        .task(
            id: ArrivalKey(
                id: asset.id, lifted: lifted, active: scenePhase == .active && router.viewer == nil && livePlayback)
        ) {
            await arrive()
        }
        .onDisappear {
            if let item, video.player.currentItem === item { video.stop() }
            playing = nil
        }
    }

    // MARK: The lifted portrait

    /// The photo in its frame with the label under it, laid out at its Step closer size, then scaled and moved onto
    /// its spot on the wall while it is not lifted.
    private func portrait(target: CGRect, page: CGSize) -> some View {
        // Under Reduce Motion the portrait fades in and out in place instead of flying.
        let onWall = !lifted && !reduceMotion
        let scale =
            onWall
            ? CGSize(width: max(0.01, origin.width / target.width), height: max(0.01, origin.height / target.height))
            : CGSize(width: 1, height: 1)
        let shift = onWall ? CGSize(width: origin.midX - target.midX, height: origin.midY - target.midY) : .zero
        let border = Self.border(target)

        return ZStack(alignment: .topLeading) {
            Color.clear
            picture(border: border)
                .frame(width: target.width, height: target.height)
                .offset(x: target.minX, y: target.minY)
                .accessibilityElement()
                .accessibilityLabel("\(LivePortraits.fullLabel(for: asset)), Live Photo")
                .accessibilityHint("Touch and hold to play with sound.")
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: "Open") { open() }
                .accessibilityAction(named: "Next") { move(by: 1) }
                .accessibilityAction(named: "Previous") { move(by: -1) }
                .accessibilityAction(named: "Close") { close() }
                .accessibilitySortPriority(2)

            Text(LivePortraits.fullLabel(for: asset))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color(hex: 0x392619))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: 0xE9D7AE), in: RoundedRectangle(cornerRadius: 3))
                .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
                .frame(width: max(target.width, 220))
                .offset(x: target.midX - max(target.width, 220) / 2, y: target.maxY + 16)
                .accessibilityHidden(true)
        }
        .frame(width: page.width, height: page.height, alignment: .topLeading)
        .scaleEffect(
            x: scale.width, y: scale.height,
            anchor: UnitPoint(x: target.midX / max(1, page.width), y: target.midY / max(1, page.height))
        )
        .offset(x: shift.width + drag.width, y: shift.height + max(0, drag.height))
        .opacity(reduceMotion && !lifted ? 0 : 1)
        .allowsHitTesting(lifted)
    }

    private static func border(_ target: CGRect) -> CGFloat { max(6, min(14, target.width * 0.035)) }

    private func picture(border: CGFloat) -> some View {
        ZStack {
            AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .preview, progressive: true)
            if playing != nil, item != nil {
                PlayerLayerView(player: video.player, gravity: .resizeAspectFill)
                    .opacity(motionShown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.18), value: motionShown)
            }
        }
        .clipped()
        .overlay {
            RoundedRectangle(cornerRadius: 1).strokeBorder(Color.black.opacity(0.5), lineWidth: 1)
        }
        .padding(border)
        .background(LivePortraitGalleryStyle.gilt, in: RoundedRectangle(cornerRadius: 3))
        .overlay(alignment: .bottomTrailing) {
            if motionShown {
                Label("LIVE", systemImage: playing == .hold ? "livephoto.play" : "livephoto")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(border + 8)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .shadow(color: .black.opacity(0.7), radius: 18, y: 14)
        .shadow(color: Color(hex: 0xFFBB68).opacity(lifted ? 0.5 : 0), radius: 26)
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .gesture(
            LongPressGesture(minimumDuration: 0.3)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($holding) { value, state, _ in
                    if case .second(true, _) = value { state = true }
                }
        )
    }

    // MARK: Controls

    private func controls(target: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            Button(action: open) {
                Text("Open")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 44)
                    .liquidGlass(in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the photo in the Viewer.")
            .frame(maxWidth: .infinity)
            .offset(y: target.maxY + 70)
            .accessibilitySortPriority(1)
        }
        .overlay(alignment: .bottomLeading) {
            Button(action: close) {
                Image(systemName: SpellLore.emblem(.livePortraits))
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: DialStyle.height, height: DialStyle.height)
                    .barGlass(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the wall")
            .padding(.leading, 12)
            .padding(.bottom, 6)
        }
        .overlay(alignment: .bottomTrailing) {
            TimelineOrb(label: "All photos") {
                guard lifted else { return }
                stopMotion()
                let border = Self.border(target)
                onAllPhotos(asset, target.insetBy(dx: border, dy: border))
            }
            .padding(.trailing, 12)
            .padding(.bottom, 6)
        }
        .allowsHitTesting(lifted)
    }

    // MARK: Gestures and actions

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard lifted, !holdStarted, playing != .hold else { return }
                let t = value.translation
                drag =
                    abs(t.width) > abs(t.height)
                    ? CGSize(width: t.width * 0.6, height: 0) : CGSize(width: 0, height: t.height)
            }
            .onEnded { value in
                guard lifted, !holdStarted else {
                    withAnimation(Self.flight) { drag = .zero }
                    return
                }
                let t = value.translation
                let predicted = value.predictedEndTranslation
                if abs(t.width) > abs(t.height), abs(t.width) > 60 || abs(predicted.width) > 160 {
                    move(by: t.width < 0 ? 1 : -1)
                } else if t.height > 90 || predicted.height > 220 {
                    close()
                } else {
                    withAnimation(Self.flight) { drag = .zero }
                }
            }
    }

    private func slide(page: CGSize) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .offset(x: direction * page.width).combined(with: .opacity),
            removal: .offset(x: -direction * page.width).combined(with: .opacity)
        )
    }

    private func move(by step: Int) {
        let next = index + step
        guard assets.indices.contains(next) else {
            withAnimation(Self.flight) { drag = .zero }
            return
        }
        Haptics.tap()
        direction = CGFloat(step)
        onMove(next)
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Self.flight) {
            index = next
            drag = .zero
        }
    }

    private func open() {
        guard lifted else { return }
        stopMotion()
        onOpen()
    }

    private func close() {
        guard lifted else { return }
        stopMotion()
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.2)) {
                lifted = false
            } completion: {
                onClosed()
            }
        } else {
            withAnimation(Self.flight) {
                lifted = false
                drag = .zero
            } completion: {
                onClosed()
            }
        }
    }

    // MARK: Motion

    private struct ArrivalKey: Equatable {
        let id: String
        let lifted: Bool
        let active: Bool
    }

    /// Plays the motion once, muted, after the portrait arrives, when the Live playback setting is on. Nothing plays
    /// by itself under Reduce Motion.
    private func arrive() async {
        guard lifted, scenePhase == .active, router.viewer == nil,
            LivePlaybackPreference.shouldAutoPlay(
                enabled: livePlayback, reduceMotion: reduceMotion,
                isLivePhoto: asset.isLivePhoto)
        else { return }
        do {
            try await Task.sleep(for: .milliseconds(450))
        } catch {
            return
        }
        guard playing == nil else { return }
        play(.arrival)
    }

    private func play(_ mode: Play) {
        guard let videoID = asset.livePhotoVideoId else { return }
        let current = item ?? VideoPlayerFactory.item(for: session.client.videoURL(videoID), client: session.client)
        item = current
        video.load(current, loop: mode == .hold)
        video.muted = mode == .arrival
        video.seek(0)
        current.seek(to: .zero, completionHandler: nil)
        video.play()
        playing = mode
        if mode == .hold { Haptics.tap() }
    }

    private func stopMotion() {
        if let item, video.player.currentItem === item { video.pause() }
        playing = nil
    }
}

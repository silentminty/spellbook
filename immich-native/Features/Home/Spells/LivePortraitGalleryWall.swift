import AVFoundation
import SwiftUI

/// Whether People and Palette offer the wall as a second view. On iPhone the switch crowds the page.
enum GalleryWallOption {
    static var isAvailable: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}

/// Position shared between a wall and its page. The center is measured at 1×, before scroll insets.
@Observable final class GalleryWallState {
    var centerX: CGFloat = 0
    var scrubTarget: GalleryWallScrubTarget?
    var projection: GalleryWallProjection?
    @ObservationIgnored var scrollY: CGFloat = 0
}

/// The wall point at the viewport center and its scale on screen, including an in-progress pinch.
struct GalleryWallProjection: Equatable {
    let centerX: CGFloat
    let scale: CGFloat
}

/// An unzoomed wall x to bring to the middle.
struct GalleryWallScrubTarget: Equatable {
    let id = UUID()
    let wallX: CGFloat
    let animated: Bool
}

struct GalleryWallFocus: Equatable {
    let id = UUID()
    let assetID: String
}

struct GalleryWallFrameContent {
    let asset: Asset
    let label: String
    let accessibilityLabel: String
}

struct GalleryWallBackdropGeometry {
    /// The committed wall geometry at the current zoom, in wall coordinates.
    let wall: LivePortraitWall
    /// Add this to a wall x to position it in scroll content.
    let leadingInset: CGFloat
    let size: CGSize
    let renderRange: ClosedRange<CGFloat>
}

struct GalleryWallPlayback {
    let video: VideoController
    let isEnabled: Bool
    let makeItem: (_ videoID: String) -> AVPlayerItem
}

/// The scrolling and zooming gallery, with the page supplying the content and frame actions.
struct LivePortraitGalleryWall<Backdrop: View>: View {
    private let layout: LivePortraitWall
    private let wall: LivePortraitWall
    private let maxZoom: CGFloat
    @Binding private var zoom: CGFloat
    private let state: GalleryWallState
    private let viewport: CGSize
    private let wallOrigin: CGPoint
    private let initialAssetID: String?
    private let initialWallX: CGFloat?
    private let initialScrollY: CGFloat
    private let focus: GalleryWallFocus?
    private let liftedID: String?
    private let emptyID: String?
    /// With no playback supplied, the frame nearest the center gets the spotlight as the wall scrolls.
    private let playback: GalleryWallPlayback?
    private let spotlightFrame: ((CGFloat) -> Int?)?
    private let frameContent: (_ frameIndex: Int) -> GalleryWallFrameContent
    private let onTap: (_ index: Int, _ photoRect: CGRect) -> Void
    private let backdrop: (GalleryWallBackdropGeometry) -> Backdrop

    init(
        layout: LivePortraitWall, maxZoom: CGFloat, zoom: Binding<CGFloat>, state: GalleryWallState, viewport: CGSize,
        wallOrigin: CGPoint = .zero, initialAssetID: String? = nil, initialWallX: CGFloat? = nil,
        initialScrollY: CGFloat = 0, focus: GalleryWallFocus? = nil,
        liftedID: String? = nil, emptyID: String? = nil, playback: GalleryWallPlayback? = nil,
        spotlightFrame: ((CGFloat) -> Int?)? = nil,
        frameContent: @escaping (Int) -> GalleryWallFrameContent, onTap: @escaping (Int, CGRect) -> Void,
        @ViewBuilder backdrop: @escaping (GalleryWallBackdropGeometry) -> Backdrop
    ) {
        self.layout = layout
        wall = layout.zoomed(zoom.wrappedValue, height: viewport.height)
        self.maxZoom = maxZoom
        _zoom = zoom
        self.state = state
        self.viewport = viewport
        self.wallOrigin = wallOrigin
        self.initialAssetID = initialAssetID
        self.initialWallX = initialWallX
        self.initialScrollY = initialScrollY
        self.focus = focus
        self.liftedID = liftedID
        self.emptyID = emptyID
        self.playback = playback
        self.spotlightFrame = spotlightFrame
        self.frameContent = frameContent
        self.onTap = onTap
        self.backdrop = backdrop
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var position = ScrollPosition()
    @State private var scrollX: CGFloat?
    @State private var scrolling = false
    @State private var jumpCount = 0
    @State private var awakeID: String?
    @State private var motion: (item: AVPlayerItem, video: VideoController)?
    @State private var motionVisible = false
    @State private var observedScrollY: CGFloat?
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

    private var leading: CGFloat { wall.centeringInsets(viewportWidth: viewport.width).leading }
    private var contentWidth: CGFloat {
        let insets = wall.centeringInsets(viewportWidth: viewport.width)
        return max(viewport.width, insets.leading + wall.width + insets.trailing)
    }
    private var initialOffset: CGFloat {
        if let initialWallX { return offset(centering: initialWallX) }
        // With no portrait asked for, start at the newest end.
        return (initialAssetID ?? wall.frames.last?.assetID).flatMap {
            wall.scrollOffset(for: $0, viewportWidth: viewport.width)
        } ?? 0
    }
    /// Zoomed in, the wall is taller than the viewport and scrolls up and down too.
    private var contentHeight: CGFloat { viewport.height * max(1, wall.scale) }
    private var scrollY: CGFloat { observedScrollY ?? min(initialScrollY, contentHeight - viewport.height) }
    private var wallX: CGFloat { (scrollX ?? initialOffset) - leading }
    private var centerX: CGFloat { wallX + viewport.width / 2 }
    private var projection: GalleryWallProjection {
        let anchorX = zoomAnchor.x * contentWidth - leading
        let visibleCenter = anchorX + (centerX - anchorX) / visualScale
        return GalleryWallProjection(centerX: visibleCenter / wall.scale, scale: wall.scale * visualScale)
    }
    private var spotlightID: String? {
        if playback != nil { return awakeID }
        if let spotlightFrame { return spotlightFrame(centerX / wall.scale).map { wall.frames[$0].assetID } }
        return wall.frontFrame(at: centerX)?.assetID
    }
    private var wakeRequest: WakeRequest? {
        guard playback?.isEnabled == true, !scrolling, !zooming, scenePhase == .active,
            let index = wall.frontFrameIndex(at: centerX)
        else { return nil }
        let asset = frameContent(index).asset
        return WakeRequest(
            id: wall.frames[index].assetID, videoID: reduceMotion ? nil : asset.livePhotoVideoId, jumpCount: jumpCount)
    }

    var body: some View {
        let maxOffset = contentWidth - viewport.width
        let maxOffsetY = contentHeight - viewport.height
        let initialAnchor = UnitPoint(
            x: maxOffset > 0 ? initialOffset / maxOffset : 0,
            y: maxOffsetY > 0 ? min(initialScrollY / maxOffsetY, 1) : 0)
        // A zoom step out shows more of the wall before it is hung again, so draw wider while it plays.
        let spread: CGFloat = zooming ? 180 + viewport.width : 180
        let renderMin = wallX - spread
        let renderMax = wallX + viewport.width + spread
        let indices = wall.visibleFrameIndices(minX: renderMin, maxX: renderMax)
        let request = wakeRequest

        ZStack {
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    let size = CGSize(width: contentWidth, height: contentHeight)
                    backdrop(
                        GalleryWallBackdropGeometry(
                            wall: wall, leadingInset: leading, size: size,
                            renderRange: renderMin...renderMax)
                    )
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    ForEach(wall.plaques.filter { (renderMin...renderMax).contains($0.x) }, id: \.x) { plaque in
                        LivePortraitYearPlaque(year: plaque.year)
                            .scaleEffect(min(1, wall.scale))
                            .position(x: plaque.x + leading, y: wall.offsetY + viewport.height * 0.43 * wall.scale)
                            .accessibilitySortPriority(-Double(plaque.x))
                    }
                    ForEach(indices, id: \.self) { index in
                        let frame = wall.frames[index]
                        let content = frameContent(index)
                        let isSpotlit = spotlightID == frame.assetID
                        LivePortraitGalleryFrame(
                            asset: content.asset, label: content.label, accessibilityLabel: content.accessibilityLabel,
                            frame: frame, height: contentHeight,
                            spotlight: isSpotlit, dimmed: awakeID != nil && !isSpotlit,
                            lifted: liftedID == frame.assetID,
                            isEmpty: emptyID == frame.assetID,
                            showsLabel: wall.scale >= 0.75,
                            player: isSpotlit ? motion?.video.player : nil, motionVisible: motionVisible
                        ) {
                            guard pinch == nil, Date().timeIntervalSince(pinchEnded) > 0.4 else { return }
                            sleep()
                            onTap(
                                index,
                                CGRect(
                                    x: wallOrigin.x + frame.rect.minX - wallX,
                                    y: wallOrigin.y + frame.rect.minY - scrollY,
                                    width: frame.rect.width, height: frame.rect.height))
                        }
                        .id(frame.assetID)
                        .offset(x: frame.rect.minX + leading)
                        .accessibilitySortPriority(-Double(frame.rect.midX))
                    }
                }
                .frame(width: contentWidth, height: contentHeight)
                .scaleEffect(visualScale, anchor: zoomAnchor)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: spotlightID)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: motionVisible)
            }
            .scrollDisabled(zooming)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Gallery wall")
            .accessibilityActions {
                if let scale = LivePortraitWall.nextZoom(from: wall.scale, max: maxZoom, zoomingIn: true) {
                    Button("Zoom in") { zoom(to: scale) }
                }
                if let scale = LivePortraitWall.nextZoom(from: wall.scale, max: maxZoom, zoomingIn: false) {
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
            .onScrollGeometryChange(for: CGPoint.self) {
                $0.visibleRect.origin
            } action: { _, origin in
                scrollX = origin.x
                observedScrollY = origin.y
                state.scrollY = origin.y
                reportCenter(scrollX: origin.x)
            }
            .onChange(of: projection, initial: true) { _, projection in state.projection = projection }
            .onScrollPhaseChange { _, phase in
                scrolling = phase != .idle
                if scrolling { sleep() }
            }
            .onChange(of: focus) { _, focus in
                guard let focus, let offset = wall.scrollOffset(for: focus.assetID, viewportWidth: viewport.width)
                else { return }
                position.scrollTo(x: offset)
            }
            .onChange(of: request) { sleep() }
            .task(id: request) {
                if let request { await wake(request) }
            }
            .onChange(of: state.scrubTarget) { _, target in
                if let target { scrub(to: target) }
            }
            .onAppear { reportCenter(scrollX: scrollX ?? initialOffset) }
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
                let start =
                    pinch
                    ?? Pinch(
                        scale: wall.scale, scrollX: scrollX ?? initialOffset, scrollY: scrollY,
                        anchor: value.startLocation)
                if pinch == nil {
                    pinch = start
                    zooming = true
                    sleep()
                    zoomAnchor = UnitPoint(
                        x: (start.scrollX + start.anchor.x) / contentWidth,
                        y: (start.scrollY + start.anchor.y) / contentHeight)
                }
                let scale = min(max(start.scale * value.magnification, LivePortraitWall.minZoom), maxZoom)
                visualScale = scale / start.scale
            }
            .onEnded { _ in
                pinchEnded = Date()
                guard let start = pinch else { return }
                pinch = nil
                let scale = start.scale * visualScale
                if scale <= LivePortraitWall.minZoom + 0.001 || scale >= maxZoom - 0.001 { Haptics.tap() }
                commit(scale, from: start.scale, scrollX: start.scrollX, scrollY: start.scrollY, anchor: start.anchor)
            }
    }

    private func reportCenter(scrollX: CGFloat) {
        state.centerX = (scrollX - leading + viewport.width / 2) / wall.scale
    }

    /// Scrolls the wall so the strip's target is in the middle.
    private func scrub(to target: GalleryWallScrubTarget) {
        let x = offset(centering: target.wallX)
        withAnimation(target.animated && !reduceMotion ? .easeOut(duration: 0.4) : nil) {
            position.scrollTo(x: x)
        }
    }

    private func offset(centering x: CGFloat) -> CGFloat {
        let offset = x * wall.scale + leading - viewport.width / 2
        return min(max(0, offset), max(0, contentWidth - viewport.width))
    }

    /// A VoiceOver zoom step around the middle of the viewport, played like a pinch. Reduce Motion: straight there.
    private func zoom(to scale: CGFloat) {
        let from = wall.scale
        guard !zooming, scale != from, from > 0 else { return }
        sleep()
        let scrollX = scrollX ?? initialOffset
        let anchor = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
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
        let x = layout.zoomScrollOffset(
            from: from, offset: scrollX, to: scale, anchorX: anchor.x, viewportWidth: viewport.width)
        let y = LivePortraitWall.zoomScrollOffsetY(
            height: viewport.height, from: from, offset: scrollY, to: scale, anchorY: anchor.y)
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
        let offset = plaque.x + leading - viewport.width / 2 + 1
        let target = min(max(0, offset), contentWidth - viewport.width)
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
            guard let videoID = request.videoID, let playback else { return }
            let video = playback.video
            let item = playback.makeItem(videoID)
            motion = (item, video)
            video.muted = true
            video.load(item)
            video.play()
            defer {
                if motion?.item === item { stopMotion() }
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
        if let motion, motion.video.player.currentItem === motion.item { motion.video.stop() }
        motion = nil
        motionVisible = false
    }

    private func sleep() {
        awakeID = nil
        stopMotion()
    }
}

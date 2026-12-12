import SwiftUI

/// 5.9 Viewer — "the frame opens" + missing-weekend strip, gestures from 5.
struct ViewerView: View {
    @State private var model: ViewerModel
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var dragOffset: CGFloat = 0
    @State private var frameOpen: CGFloat = 1
    @State private var initialID: String?
    @State private var livePlaying = false
    @State private var share = ShareFlow()
    @State private var confirmDelete = false
    @State private var showStack = false
    @State private var stackOverride: [String: Asset] = [:]
    @State private var showInspector = true
    @State private var closing = false
    /// The photo sphere open in the 360° view, if any.
    @State private var sphere: Asset?
    /// Height of the bottom controls (filmstrip + details card), measured.
    @State private var bottomChrome: CGFloat = 250

    /// Top of the photo frame: below the top bar.
    private static let frameTop: CGFloat = 54 + 44 + 14

    init(request: ViewerRequest, session: Session) {
        _model = State(initialValue: ViewerModel(request: request, session: session))
    }

    private var isPad: Bool { hSize == .regular }

    /// iPhone with controls showing: the photo sits in a rounded frame between them.
    /// Tapping (controls hidden) or zooming lets it fill the screen.
    private var framed: Bool { !isPad && model.chromeVisible && !model.zoomed }

    /// Where the photo frame may sit, or nil for full screen. Videos leave room for their controls.
    private func frameRegion(size: CGSize, video: Bool) -> CGRect? {
        guard framed else { return nil }
        let top = Self.frameTop, bottom = bottomChrome + 12 + (video ? 60 : 0)
        return CGRect(x: 12, y: top, width: max(1, size.width - 24), height: max(1, size.height - top - bottom))
    }

    /// The on-screen rectangle of an asset's image.
    private func mediaRect(_ a: Asset, size: CGSize) -> CGRect {
        if let r = frameRegion(size: size, video: a.isVideo) {
            return Self.fittedRect(ratio: displayRatio(a, size: size), in: r.size).offsetBy(dx: r.minX, dy: r.minY)
        }
        return Self.fittedRect(ratio: displayRatio(a, size: size), in: size)
    }

    /// Panoramas fill the page height and pan, so their visible area is the whole page.
    private func displayRatio(_ a: Asset, size: CGSize) -> Double {
        a.isPanorama && !a.isVideo ? Double(size.width / max(1, size.height)) : a.ratio
    }

    var body: some View {
        @Bindable var model = model
        GeometryReader { geo in
            ZStack {
                backdrop
                pager(size: geo.size)
                    .mask { frameMask(size: geo.size) }
                faceTagOverlay(size: geo.size)
                if model.chromeVisible && dragOffset == 0 {
                    chrome(size: geo.size).transition(.opacity)
                }
                if panoramaFullScreen && !model.zoomed && dragOffset == 0 {
                    panoramaDone.transition(.opacity)
                }
                if let s = sphere {
                    PhotoSphereView(asset: s) { withAnimation(Motion.fade) { sphere = nil } }
                        .transition(.opacity)
                        .zIndex(10)
                }
            }
            .offset(y: max(0, dragOffset))
            .scaleEffect(1 - min(0.18, max(0, dragOffset) / 1400))
            .background(Color.black.opacity(1 - min(0.7, Double(max(0, dragOffset)) / 500)).ignoresSafeArea())
            .simultaneousGesture(verticalDrag, isEnabled: !model.zoomed && sphere == nil)
        }
        .ignoresSafeArea()
        .statusBarHidden(!model.chromeVisible || sphere != nil)
        .persistentSystemOverlays(model.chromeVisible ? .automatic : .hidden)
        .interactiveDismissDisabled()
        .animation(Motion.fade, value: model.chromeVisible)
        .sheet(isPresented: $model.showDetails) {
            if let a = model.current {
                AssetDetailsView(asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? []) { pid in
                    model.showDetails = false
                    router.openPeople(pid)
                }
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(32)
            }
        }
        .inspector(isPresented: Binding(get: { isPad && showInspector }, set: { showInspector = $0 })) {
            if let a = model.current {
                AssetDetailsView(asset: a, detail: model.currentDetail, faces: model.faces[a.id] ?? []) { router.openPeople($0) }
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 380)
                    .background(Tokens.ground.opacity(0.6))
            }
        }
        .sheet(isPresented: $confirmDelete) {
            DeleteConfirmSheet(count: 1) {
                deleteCurrent(force: false)
            } onPermanent: {
                deleteCurrent(force: true)
            }
        }
        .shareFlow(share)
        .task(id: model.currentID) {
            livePlaying = false
            model.faceTag = nil
            await model.onCurrentChanged()
        }
        .onAppear(perform: startFrameOpen)
        .onKeyPress(.leftArrow) { model.go(-1); return .handled }
        .onKeyPress(.rightArrow) { model.go(1); return .handled }
        .onKeyPress(.escape) {
            if sphere != nil { withAnimation(Motion.fade) { sphere = nil } } else { close() }
            return .handled
        }
        .background {
            Group {
                Button("Close") { close() }.keyboardShortcut(.cancelAction)
                Button("Move to Trash") { confirmDelete = true }.keyboardShortcut(.delete, modifiers: [])
            }
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    // MARK: Backdrop — blurred copy that breathes, accent re-tints.

    private var backdrop: some View {
        ZStack {
            Color.black
            if let a = model.current {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { ctx in
                    let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                    AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                        .scaleEffect(1.25 + 0.05 * sin(t * 2 * .pi / 6))
                        .blur(radius: 50)
                        .opacity(0.55 + 0.1 * sin(t * 2 * .pi / 6))
                }
                .id(a.id)
                .transition(.opacity)
                Color.black.opacity(0.35)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: model.currentID)
        .accessibilityHidden(true)
    }

    // MARK: Pager

    private func pager(size: CGSize) -> some View {
        @Bindable var model = model
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(model.assets) { a in
                    page(stackOverride[a.id] ?? a, isCurrent: a.id == model.currentID, size: size)
                        .frame(width: size.width, height: size.height)
                        .id(a.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $model.currentID)
        .scrollDisabled(model.zoomed)
        .scrollIndicators(.hidden)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: framed)
        .onChange(of: model.currentID) { Haptics.tick() }
    }

    @ViewBuilder
    private func page(_ a: Asset, isCurrent: Bool, size: CGSize) -> some View {
        let framing = FramedMedia(ratio: displayRatio(a, size: size), size: size, region: frameRegion(size: size, video: a.isVideo))
        if a.isVideo {
            VideoPage(asset: a, isCurrent: isCurrent, showControls: model.chromeVisible, framing: framing,
                      controlsBottom: isPad ? 210 : bottomChrome + 10)
                .contentShape(Rectangle())
                .onTapGesture { model.chromeVisible.toggle() }
        } else {
            PhotoPage(asset: a, isCurrent: isCurrent, livePlaying: isCurrent ? $livePlaying : .constant(false)) { zoom in
                // A neighbouring page laying out (e.g. a panorama filling its height) must not lock paging.
                guard isCurrent else { return }
                let z = zoom > 1.02
                if model.zoomed != z { model.zoomed = z; if z { model.chromeVisible = false } }
            } onTap: {
                if a.isPhotoSphere { withAnimation(Motion.fade) { sphere = a } } else { model.chromeVisible.toggle() }
            } onLongPress: { unit, began in
                handleLongPress(a, unit: unit, began: began, size: size)
            }
            .modifier(framing)
        }
    }

    // MARK: "The frame opens"

    /// Face-source openings start masked tight on the face and open to the
    /// full photo; the photo itself never moves, so the face stays still.
    private func frameMask(size: CGSize) -> some View {
        let full = CGRect(origin: .zero, size: size)
        var rect = full
        var radius: CGFloat = 0
        if case .face(_, let unit) = model.source, model.currentID == initialID, frameOpen < 1, let a = model.current {
            let fit = Self.fittedRect(ratio: a.ratio, in: size)
            let side = max(unit.width * fit.width, unit.height * fit.height) * 1.5
            let cx = fit.minX + unit.midX * fit.width, cy = fit.minY + unit.midY * fit.height
            let face = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
            rect = face.interpolated(to: full, t: frameOpen)
            radius = (side / 2) * (1 - frameOpen)
        }
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }

    static func fittedRect(ratio: Double, in size: CGSize) -> CGRect {
        let r = CGFloat(max(0.05, ratio))
        var w = size.width, h = w / r
        if h > size.height { h = size.height; w = h * r }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func startFrameOpen() {
        initialID = model.currentID
        guard case .face = model.source else { return }
        frameOpen = 0
        model.chromeVisible = false
        withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.75, dampingFraction: 0.86).delay(0.12)) { frameOpen = 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(Motion.fade) { model.chromeVisible = true }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        if case .face = model.source, model.currentID == initialID, !reduceMotion {
            // Closes back to the crop.
            model.chromeVisible = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { frameOpen = 0; dragOffset = 0 }
            Task {
                try? await Task.sleep(for: .milliseconds(380))
                dismiss()
            }
        } else {
            dismiss()
        }
    }

    // MARK: Vertical gestures — down closes, up opens details.

    /// iPhone panorama shown full screen: swipe down returns to the framed view
    /// (filmstrip and controls) instead of closing the viewer.
    private var panoramaFullScreen: Bool {
        !isPad && !model.chromeVisible && (model.current?.isPanorama ?? false) && !(model.current?.isVideo ?? false)
    }

    /// Done (top right) while a panorama fills the screen: back to the framed view.
    private var panoramaDone: some View {
        VStack {
            HStack {
                Spacer()
                Button { model.chromeVisible = true; Haptics.tick() } label: {
                    Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .glassCapsule(fill: 0.14)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the photo in its frame with the filmstrip")
            }
            .padding(.horizontal, 12)
            .padding(.top, 54)
            Spacer()
        }
    }

    private var verticalDrag: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) * 1.3, !panoramaFullScreen else { return }
                if v.translation.height > 0 { dragOffset = v.translation.height }
            }
            .onEnded { v in
                let dy = v.translation.height, dx = v.translation.width
                defer { if !closing { withAnimation(Motion.spring) { dragOffset = 0 } } }
                guard abs(dy) > abs(dx) * 1.3 else { return }
                if panoramaFullScreen, dy > 60 || v.predictedEndTranslation.height > 200 {
                    model.chromeVisible = true
                    Haptics.tick()
                } else if dy > 120 || v.predictedEndTranslation.height > 300 {
                    close()
                } else if dy < -70 {
                    if isPad { showInspector = true } else { model.showDetails = true }
                }
            }
    }

    // MARK: Long-press a face → "Maya over time →"

    private func handleLongPress(_ a: Asset, unit: CGPoint, began: Bool, size: CGSize) {
        if began, let face = model.face(at: unit, assetID: a.id), let p = face.person {
            let fit = mediaRect(a, size: size)
            let pt = CGPoint(x: fit.minX + face.unitRect.midX * fit.width, y: fit.minY + face.unitRect.minY * fit.height)
            Haptics.tap()
            withAnimation(Motion.spring) { model.faceTag = (p.id, p.name.isEmpty ? "This person" : p.name, pt) }
            return
        }
        if a.isLivePhoto { livePlaying = began }
    }

    @ViewBuilder private func faceTagOverlay(size: CGSize) -> some View {
        if let tag = model.faceTag {
            Button {
                router.openPeople(tag.personId)
            } label: {
                HStack(spacing: 6) {
                    Text("\(tag.name) over time").font(.subheadline.weight(.bold))
                    Image(systemName: "arrow.right").font(.caption.weight(.heavy))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(Capsule().fill(session.ambient.accent))
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .position(x: min(max(110, tag.point.x), size.width - 110), y: max(80, tag.point.y - 30))
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .onTapGesture {}
        }
    }

    // MARK: Chrome

    @ViewBuilder
    private func chrome(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if let a = model.current { bottomControls(a) }
            }
            .padding(.top, 54)
            badges(size: size)
        }
    }

    /// Filmstrip, then (iPhone) the details card.
    private func bottomControls(_ a: Asset) -> some View {
        VStack(spacing: 10) {
            MissingWeekendStrip(assets: model.assets, currentIndex: model.index) { i in
                if let id = model.assets[safe: i]?.id { model.select(id) }
            }
            if !isPad {
                DetailsPeekCard(isFavorite: session.actions.isFavorite(a)) {
                    Task { await session.actions.toggleFavorite(a) }
                } onShare: {
                    share.share([a.id], client: session.client)
                } onDelete: {
                    confirmDelete = true
                } onExpand: {
                    model.showDetails = true
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.bottom, isPad ? 34 : 26)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChrome = $0 }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(systemName: "chevron.down", label: "Close") { close() }
            Spacer()
            if let a = model.current {
                VStack(spacing: 0) {
                    Text(dateTitle(a)).font(.subheadline.weight(.bold)).tabular()
                    Text([AssetText.place(a, model.currentDetail).map { $0.components(separatedBy: ",").first ?? $0 }, typeLabel(a)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                }
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .glassCapsule(fill: 0.12)
                .accessibilityElement(children: .combine)
            }
            Spacer()
            moreMenu
        }
        .padding(.horizontal, 12)
    }

    /// "Today, 15:12", "Yesterday, 09:30", "Thu, Dec 10, 18:42", "Jul 4, 2025, 21:05".
    private func dateTitle(_ a: Asset) -> String {
        let todayLocal = LocalClock.local(fromUTC: Date(), offsetHours: a.localOffsetHours)
        let days = LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(a.localDate), to: LocalClock.startOfDay(todayLocal)).day ?? 0
        let day: String
        switch days {
        case 0: day = "Today"
        case 1: day = "Yesterday"
        case 2..<7: day = LocalClock.string(a.localDate, .weekdayDayMonth)
        default:
            day = LocalClock.year(a.localDate) == LocalClock.year(todayLocal)
                ? LocalClock.string(a.localDate, .dayMonth) : LocalClock.string(a.localDate, .dayMonthYear)
        }
        return "\(day), \(LocalClock.clock(a.localDate))"
    }

    private func typeLabel(_ a: Asset) -> String {
        let live = model.currentDetail?.livePhotoVideoId != nil || a.isLivePhoto
        if a.isVideo { return "Video" }
        if live { return "Live Photo" }
        return a.typeLabel
    }

    private var moreMenu: some View {
        Menu {
            if let a = model.current {
                Button { Task { await session.actions.toggleFavorite(a) } } label: {
                    Label(session.actions.isFavorite(a) ? "Unfavorite" : "Favorite", systemImage: session.actions.isFavorite(a) ? "heart.slash" : "heart")
                }
                Button { share.share([a.id], client: session.client) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                Button { share.share([a.id], client: session.client) } label: { Label("Download original", systemImage: "arrow.down.circle") }
                Button { if isPad { showInspector.toggle() } else { model.showDetails = true } } label: { Label("Info", systemImage: "info.circle") }
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).glassCircle(fill: 0.12)
        }
        .accessibilityLabel("More")
    }

    /// Small badges on the photo's top-left corner: Live, RAW, Panorama, stack.
    @ViewBuilder private func badges(size: CGSize) -> some View {
        if let a = model.current {
            let r = mediaRect(a, size: size)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if a.isLivePhoto {
                        MediaBadge { Image(systemName: livePlaying ? "livephoto.play" : "livephoto"); Text("LIVE") }
                            .accessibilityLabel(livePlaying ? "Live Photo, playing" : "Live Photo")
                            .accessibilityHint("Touch and hold the photo to play")
                    }
                    if model.currentDetail.map({ Asset(dto: $0).isRaw }) ?? a.isRaw {
                        MediaBadge { Text("RAW") }
                    }
                    if a.isPhotoSphere {
                        Button { withAnimation(Motion.fade) { sphere = a } } label: {
                            MediaBadge { Image(systemName: "rotate.3d"); Text("360°") }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo sphere")
                        .accessibilityHint("Opens the 360° view")
                    } else if a.isPanorama {
                        MediaBadge { Image(systemName: "pano"); Text("PANO") }.accessibilityLabel("Panorama")
                    }
                    if let n = a.stackCount, n > 1 {
                        Button { showStack.toggle(); Task { await model.loadStack(a) } } label: {
                            MediaBadge {
                                Image(systemName: "square.stack.3d.up.fill")
                                Text("\(stackPosition(a)) of \(n)")
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(DragGesture(minimumDistance: 10).onEnded { v in
                            if v.translation.height < -10 { showStack = true; Task { await model.loadStack(a) } }
                        })
                        .accessibilityLabel("Stack, \(stackPosition(a)) of \(n)")
                        .accessibilityHint("Browse the stack")
                    }
                }
                .frame(minHeight: 44)
                if showStack, let sid = a.stackId, let items = model.stackAssets[sid] {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(items) { s in
                                AssetTile(asset: s, size: 54, radius: 10, showBadges: false)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: (stackOverride[a.id]?.id ?? a.id) == s.id ? 2 : 0))
                                    .onTapGesture { stackOverride[a.id] = s.id == a.id ? nil : s }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: max(80, min(r.width, size.width - 24) - 20), alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .glass(cornerRadius: 18, fill: 0.10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.leading, max(12, r.minX + 10))
            .padding(.top, max(r.minY, Self.frameTop - 6))
        }
    }

    private func stackPosition(_ a: Asset) -> Int {
        guard let sid = a.stackId, let items = model.stackAssets[sid] else { return 1 }
        let shown = stackOverride[a.id]?.id ?? a.id
        return (items.firstIndex { $0.id == shown } ?? 0) + 1
    }

    // MARK: Delete

    private func deleteCurrent(force: Bool) {
        guard let id = model.removeCurrent() else { return }
        Task {
            if force { await session.actions.deletePermanently([id]) } else { await session.actions.moveToTrash([id]) }
        }
        if model.assets.isEmpty { dismiss() }
    }
}

/// Photo page: preview (progressive from thumbnail) → full size when zoomed.
struct PhotoPage: View {
    let asset: Asset
    let isCurrent: Bool
    @Binding var livePlaying: Bool
    var onZoom: (CGFloat) -> Void
    var onTap: () -> Void
    var onLongPress: (CGPoint, Bool) -> Void

    @Environment(Session.self) private var session
    @State private var image: UIImage?
    @State private var wantsFull = false

    var body: some View {
        ZStack {
            if let image {
                ZoomableImage(image: image, fillHeight: asset.isPanorama, onZoom: { z in
                    onZoom(z)
                    if z > 1.3, !wantsFull { wantsFull = true }
                }, onLongPress: onLongPress, onTap: onTap)
            } else {
                AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .thumbnail, contentMode: .fit)
                    .onTapGesture(perform: onTap)
            }
            if let vid = asset.livePhotoVideoId {
                LivePhotoOverlay(videoId: vid, playing: $livePlaying)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(asset.accessibilityLabel)
        .accessibilityAddTraits(.isImage)
        .task(id: asset.id) {
            let p = session.pipeline
            if let hit = p.cached(asset.id, .fullsize) ?? p.cached(asset.id, .preview) {
                image = hit
            } else {
                if let t = p.cached(asset.id, .thumbnail) { image = t }
                if let pv = try? await p.image(asset.id, .preview) { image = pv }
            }
        }
        .task(id: wantsFull) {
            guard wantsFull, let full = try? await session.pipeline.image(asset.id, .fullsize) else { return }
            image = full
        }
    }
}

/// Fits full-screen media into a rounded frame inside `region` (nil = full screen,
/// no frame). It scales the full-screen view instead of resizing it, so the zoom
/// view keeps its layout and the change animates.
struct FramedMedia: ViewModifier {
    let ratio: Double
    let size: CGSize
    let region: CGRect?

    func body(content: Content) -> some View {
        let full = ViewerView.fittedRect(ratio: ratio, in: size)
        let target = region.map { ViewerView.fittedRect(ratio: ratio, in: $0.size).offsetBy(dx: $0.minX, dy: $0.minY) } ?? full
        let s = full.width > 0 ? max(0.05, target.width / full.width) : 1
        let on = region != nil
        let shape = RoundedRectangle(cornerRadius: on ? 26 / s : 0, style: .continuous)
        content
            .frame(width: size.width, height: size.height)
            .mask { shape.frame(width: full.width, height: full.height).position(x: full.midX, y: full.midY) }
            .overlay {
                shape.strokeBorder(Color.white.opacity(on ? 0.2 : 0), lineWidth: 1 / s)
                    .frame(width: full.width, height: full.height).position(x: full.midX, y: full.midY)
                    .allowsHitTesting(false)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(on ? 0.5 : 0), radius: 30, y: 18)
            .scaleEffect(s)
            .offset(x: target.midX - full.midX, y: target.midY - full.midY)
    }
}

/// A small dark capsule on the photo's corner.
struct MediaBadge<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 4) { content }
            .font(.caption2.weight(.heavy))
            .tracking(0.6)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
    }
}

extension CGRect {
    func interpolated(to o: CGRect, t: CGFloat) -> CGRect {
        CGRect(x: minX + (o.minX - minX) * t, y: minY + (o.minY - minY) * t,
               width: width + (o.width - width) * t, height: height + (o.height - height) * t)
    }
}

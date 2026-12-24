import SwiftUI

/// The Wide world page: a panorama or 360° photo stands around you as a ring, then you are inside it, dragging, or
/// turning the phone if you want that, to see the rest. The others are on All places.
/// Spec: `docs/spells/wide-world.md`.
struct WideWorldView: View {
    /// The photo to open on; nil, or one that doesn't count, opens today's place.
    let assetID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage("wideWorld.hintSeen") private var hintSeen = false
    /// Whether turning the phone turns the view.
    @AppStorage("wideWorld.followsPhone") private var followsPhone = false

    /// The page's own place: it is set when the page opens and doesn't follow today's.
    @State private var current: Asset?
    @State private var controller = WideWorldController()
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var share = ShareFlow()
    /// Whether you are inside the photo, or stepping there.
    @State private var inside = false
    /// A tap inside hides the words and buttons, so that only the photo is left.
    @State private var bare = false

    private static let night = Color(hex: 0x060812)

    private var store: WideWorldStore { session.wideWorld }

    private var onTop: Bool {
        let section = stackSection ?? router.section
        guard router.section == section, !router.showSearch, router.viewer == nil, share.items == nil,
              case .wideWorld? = router.paths[section]?.last else { return false }
        return true
    }

    /// VoiceOver always has its buttons, and there are always some at the ring.
    private var showsChrome: Bool { !bare || !inside || voiceOver }

    private var canFollowPhone: Bool { SharedDeviceMotion.shared.isAvailable && !reduceMotion }

    private var active: Bool { current != nil && onTop && scenePhase == .active }

    var body: some View {
        ZStack {
            Self.night.ignoresSafeArea()
            if let current {
                photo(current)
                Group {
                    fades
                    words(current)
                }
                .opacity(showsChrome ? 1 : 0)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { topBar.chrome(showsChrome) }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar.chrome(showsChrome) }
        .statusBarHidden(!showsChrome)
        .persistentSystemOverlays(showsChrome ? .automatic : .hidden)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .shareFlow(share)
        .debugFlight { openAllPhotos() }
        .onAppear {
            controller.configure(pipeline: session.pipeline, client: session.client)
            controller.onTap = { withAnimation(Motion.fade) { bare.toggle() } }
            controller.onTurned = {
                if !hintSeen { withAnimation(Motion.fade) { hintSeen = true } }
            }
            controller.onStep = { goingIn in
                withAnimation(Motion.fade) {
                    inside = goingIn
                    bare = false
                }
            }
            controller.setReduceMotion(reduceMotion)
            controller.setFollowsPhone(followsPhone)
            if current == nil { adopt() } else { controller.resume() }
            takePick()
            controller.setActive(active)
        }
        .onChange(of: active, initial: true) {
            controller.setActive(active)
            if active { takePick() }
        }
        .onChange(of: reduceMotion) { controller.setReduceMotion(reduceMotion) }
        .onChange(of: followsPhone) { controller.setFollowsPhone(followsPhone) }
        .onDisappear {
            controller.suspend()
            // They hold this view, which holds the controller: without this the page and its picture would stay in memory.
            controller.onTap = {}
            controller.onTurned = {}
            controller.onStep = { _ in }
        }
        .onChange(of: store.today?.id) { adopt() }
        .onChange(of: store.places) { old, new in follow(from: old, to: new) }
    }

    // MARK: The place

    private func adopt() {
        guard current == nil, let place = store.places.first(where: { $0.id == assetID }) ?? store.today else { return }
        controller.show(place)
        controller.open(inside: false)
        settled(on: place)
        controller.setActive(active)
    }

    /// The page is on this place now.
    private func settled(on place: Asset) {
        current = place
        store.markOpened(place.id)
    }

    /// The photo on show was deleted: on to the next one. A library that is only reloading doesn't move the page.
    private func follow(from old: [Asset], to new: [Asset]) {
        guard let current else { return adopt() }
        guard !new.contains(where: { $0.id == current.id }),
              session.actions.removedIDs.contains(current.id) || session.library.hasFreshCompleteTimeline else { return }
        if let next = WideWorldRules.place(after: current.id, in: old, remaining: new) {
            controller.show(next)
            settled(on: next)
        } else {
            self.current = nil
        }
    }

    // MARK: Stage

    private func photo(_ asset: Asset) -> some View {
        ZStack {
            PhotoFlightAnchorView(anchor: flightAnchor)
            WideWorldSceneView(controller: controller)
                .accessibilityElement()
                .accessibilityLabel(label(asset))
                .accessibilityAddTraits(inside ? .isImage : .isButton)
                .accessibilityAction { if !inside { controller.step(inside: true) } }
                .accessibilityAction(named: "Next place") { go(by: 1) }
                .accessibilityAction(named: "Previous place") { go(by: -1) }
                .accessibilityAction(named: inside ? "Step out" : "Step inside") { controller.step(inside: !inside) }
        }
        .ignoresSafeArea()
    }

    private var fades: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Self.night.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, Self.night.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                .frame(height: 330)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func words(_ asset: Asset) -> some View {
        let month = LocalClock.string(asset.localDate, .monthLongYear)
        let place = WideWorldRules.placeName(asset)
        return VStack(spacing: 2) {
            Spacer(minLength: 0)
            if !hintSeen, inside {
                PhotoChip {
                    let turns = followsPhone && canFollowPhone
                    Image(systemName: turns ? "rotate.3d" : "hand.draw")
                    Text(turns ? "Turn around, or drag" : "Drag to look around")
                }
                .padding(.bottom, 16)
                .transition(.opacity)
            }
            Text(place ?? month)
                .font(.system(size: 44, weight: .ultraLight))
                .lineLimit(1).minimumScaleFactor(0.5)
            if place != nil {
                Text(asset.isPhotoSphere ? "\(month) · 360°" : month)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 20)
        .padding(.bottom, 28)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var emptyState: some View {
        if store.spellAvailability != nil, !store.isAvailable {
            VStack(spacing: 12) {
                Image(systemName: SpellLore.emblem(.wideWorld))
                    .font(.system(size: 30))
                    .foregroundStyle(Tokens.textSecondary)
                    .accessibilityHidden(true)
                Text(WideWorldRules.unavailable.reason ?? "")
                    .font(.headline).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
        } else {
            ProgressView().tint(.white).controlSize(.large)
        }
    }

    // MARK: Bars

    private var topBar: some View {
        HStack(spacing: 8) {
            Text(SpellID.wideWorld.title)
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let current {
                if inside {
                    topButton("arrow.down.right.and.arrow.up.left", label: "Step out") { controller.step(inside: false) }
                        .transition(.opacity)
                    if canFollowPhone {
                        topButton(followsPhone ? "gyroscope" : "hand.draw", label: "Move the phone to look around") {
                            followsPhone.toggle()
                        }
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityValue(followsPhone ? "On" : "Off")
                        .transition(.opacity)
                    }
                }
                if store.places.count > 1 {
                    topButton("rectangle.grid.1x2", label: "All places") {
                        openPlaces(from: current)
                    }
                }
                topButton("square.and.arrow.up", label: "Share") { share.share([current.id], client: session.client) }
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, 20).padding(.trailing, 14).padding(.top, 2)
    }

    private func topButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            BackOrb()
            Spacer(minLength: 4)
            if current != nil {
                if inside {
                    WideWorldStripControl(controller: controller)
                        .transition(.opacity)
                } else {
                    stepInside
                        .transition(.opacity)
                }
                Spacer(minLength: 4)
                TimelineOrb { openAllPhotos() }
                    .accessibilityLabel("All photos")
            } else {
                Color.clear.frame(width: DialStyle.height, height: DialStyle.height)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private var stepInside: some View {
        Button {
            Haptics.tap()
            controller.step(inside: true)
        } label: {
            Text("Step inside")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(hex: 0x14101C))
                .lineLimit(1)
                .padding(.horizontal, 24)
                .frame(height: 48)
                .background(.white, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: Actions

    /// To the next place (1) or the one before (-1), for VoiceOver; the finger picks from All places.
    private func go(by step: Int) {
        guard let current, let place = WideWorldRules.neighbor(of: current.id, by: step, in: store.places) else { return }
        controller.show(place)
        settled(on: place)
    }

    /// Stands inside the photo picked on All places.
    private func takePick() {
        guard let id = router.takeWideWorldPick(), let place = store.places.first(where: { $0.id == id }) else { return }
        controller.show(place)
        controller.open(inside: true)
        settled(on: place)
    }

    /// From inside, the photo flies into its card, as it does into All photos.
    private func openPlaces(from current: Asset) {
        controller.stopCoasting()
        flightAnchor.pose = controller.flightPose(assetID: current.id)
        let flight = reduceMotion ? nil : PhotoFlight(assetID: current.id, from: flightAnchor, leaving: .blur(thumbhash: current.thumbhash))
        router.openWideWorldPlaces(current: current.id, flying: flight, in: stackSection ?? router.section)
    }

    /// The photo leaves the screen and flies into its tile.
    private func openAllPhotos() {
        guard let current else { return }
        Haptics.tick()
        controller.stopCoasting()
        flightAnchor.pose = controller.flightPose(assetID: current.id)
        router.flyToAllPhotos(current, from: flightAnchor, leaving: .blur(thumbhash: current.thumbhash),
                              timeline: session.timeline, reduceMotion: reduceMotion)
    }

    private func label(_ asset: Asset) -> String {
        WideWorldRules.label(for: asset, monthYear: LocalClock.string(asset.localDate, .monthLongYear),
                             index: store.places.firstIndex { $0.id == asset.id }, count: store.places.count)
    }
}

private extension View {
    /// The bars keep their room while hidden, so nothing moves when they come back.
    func chrome(_ shown: Bool) -> some View {
        opacity(shown ? 1 : 0).allowsHitTesting(shown).accessibilityHidden(!shown)
    }
}

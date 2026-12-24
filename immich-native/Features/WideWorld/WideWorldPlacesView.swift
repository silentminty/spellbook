import SwiftUI

/// Every panorama and 360° photo, by visit, as little worlds along a path that leads back in time. It lies under every
/// photo of the spell. A tap goes inside; coming back, the photo shrinks into its ring.
/// Spec: `docs/spells/wide-world.md`, "All places".
struct WideWorldPlacesView: View {
    /// The photo to stand at first; nil is today's.
    let current: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controller = WideWorldPathController()
    @State private var hasOpened = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0

    private var store: WideWorldStore { session.wideWorld }

    private var section: AppSection { stackSection ?? router.section }

    private var isOnTop: Bool {
        if router.section == section, case .wideWorldPlaces? = router.paths[section]?.last { true } else { false }
    }

    private var isActive: Bool {
        isOnTop && scenePhase == .active && !router.showSearch && router.viewer == nil
    }

    var body: some View {
        let visits = store.visits
        // Plain properties: they have to be there before the first ring is made.
        let _ = configure()
        path(visits)
            .overlay(alignment: .topLeading) { heading(visits) }
            .safeAreaInset(edge: .bottom) { bottomBar(visits) }
            .foregroundStyle(.white)
            .background(Color(hex: 0x060812).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: visits.isEmpty, initial: true) { open() }
            .onChange(of: store.today?.id) { open() }
            .onChange(of: isOnTop, initial: true) {
                if isOnTop, let journey = router.wideWorldJourney, journey.isOut { Task { await land(journey) } }
            }
    }

    private func configure() {
        controller.pipeline = session.pipeline
        controller.name = { [store] in store.name(for: $0) }
        controller.onOpen = { goInside($0) }
    }

    /// The first time there is something to show, the path stands at the photo from Home.
    private func open() {
        guard !hasOpened, !store.visits.isEmpty else { return }
        guard let place = store.places.first(where: { $0.id == current }) ?? store.today else { return }
        hasOpened = true
        controller.stand(at: place.id)
        store.markOpened(place.id)
    }

    private func path(_ visits: [WideWorldVisit]) -> some View {
        let places = store.places
        return WideWorldPathView(controller: controller, visits: visits, isActive: isActive, stands: reduceMotion)
            // Not sideways: on iPad the sidebar is there.
            .ignoresSafeArea(edges: .vertical)
            .accessibilityRepresentation {
                ScrollView {
                    LazyVStack {
                        ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                            Button(label(place, index: index, count: places.count)) { goInside(place) }
                                .accessibilityHint("Stands inside this photo")
                        }
                    }
                }
            }
    }

    private func label(_ place: Asset, index: Int, count: Int) -> String {
        WideWorldRules.label(for: place, place: store.name(for: place)?.spoken,
                             monthYear: LocalClock.string(place.localDate, .monthLongYear), index: index, count: count)
    }

    private func heading(_ visits: [WideWorldVisit]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("all places").font(.system(size: titleSize, weight: .ultraLight))
                .accessibilityAddTraits(.isHeader)
            if !visits.isEmpty {
                Text(WideWorldRules.countLine(visits))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16).padding(.top, 12)
        .allowsHitTesting(false)
    }

    private func bottomBar(_ visits: [WideWorldVisit]) -> some View {
        HStack {
            BackOrb()
            if visits.count > 1 {
                WideWorldTimeline(map: WideWorldVisit.strip(visits), controller: controller)
            } else {
                Spacer()
            }
            TimelineOrb(label: "All photos") { router.push(.allPhotos, in: section) }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color(hex: 0x060812).opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -46).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }

    // MARK: In and out

    private func goInside(_ place: Asset) {
        // A second tap while the page is leaving.
        guard case .wideWorldPlaces? = router.paths[section]?.last else { return }
        Haptics.tap()
        let route = Route.wideWorld(assetID: place.id)
        guard !reduceMotion, let ring = controller.ring(for: place.id), let window = ring.window, let lent = ring.lend() else {
            router.push(route, in: section)
            return
        }
        router.wideWorldJourney?.finish()
        router.wideWorldJourney = .into(lent.view, yaw: lent.from.yaw, ring: lent.from.ring, in: window) { [router] in
            lent.backToShelf()
            router.wideWorldJourney = nil
        }
        router.swapPages(in: section) { $0.append(route) }
    }

    /// Waits for the path to stand at the photo, then lets it shrink into its ring.
    private func land(_ journey: WideWorldJourney) async {
        // Appearing again asks twice.
        guard controller.awaited == nil else { return }
        guard let id = journey.assetID else { return journey.finish() }
        controller.awaited = id
        controller.stand(at: id)
        var frames = 0
        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(16))
            guard let ring = controller.ring(for: id), ring.landing != nil else { continue }
            frames += 1
            // Its own scene has to be drawn before it can take over.
            guard ring.isLiveReady || frames > 30 else { continue }
            return journey.land({ [controller] in controller.ring(for: id)?.landing }, arrived: { [controller] in controller.awaited = nil })
        }
        controller.awaited = nil
        journey.finish()
    }
}

/// The month strip with a mark for every visit. The path and the strip follow each other.
private struct WideWorldTimeline: View {
    let map: MonthStripMap<String>
    let controller: WideWorldPathController
    /// The mark the finger started from.
    @State private var start: Int?

    private var last: Int { map.stops.count - 1 }
    /// The path runs from the newest visit back, the strip toward it.
    private var place: Double { Double(last) - controller.position }
    private var index: Int { min(last, max(0, Int(place.rounded()))) }

    var body: some View {
        MonthStrip(ticks: map.ticks, end: map.end, position: map.x(at: place),
                   label: { x in map.nearest(x).map { map.stops[$0].label } ?? "" },
                   detent: map.nearest,
                   drag: { x in
                       if start == nil { start = index }
                       controller.follow(Double(last) - map.place(at: x))
                   },
                   release: { current, rest in
                       let from = start ?? index
                       start = nil
                       // As far as the fling carries, and at least one visit.
                       let far = map.nearest(rest)
                       go(to: far == from ? map.landing(from: from, current: current, rest: rest) : far)
                   },
                   tap: { x in Haptics.tick(); go(to: map.tapped(from: index, at: x)) })
            .accessibilityLabel("Timeline")
            .accessibilityHint("Swipe up or down to move a visit.")
            .accessibilityAdjustableAction { go(to: index + ($0 == .increment ? 1 : -1)) }
    }

    private func go(to next: Int?) {
        guard let next, map.stops.indices.contains(next) else { return }
        controller.walk(to: last - next)
    }
}

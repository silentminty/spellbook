import SwiftUI

/// Every panorama and 360° photo as a little world: a ring with the small figure in it, turning as you scroll. It
/// lies under every photo of the spell. A tap goes inside; coming back, the photo shrinks into its ring.
/// Spec: `docs/spells/wide-world.md`, "All places".
struct WideWorldPlacesView: View {
    /// The photo first opened over this page, scrolled to.
    let current: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shelf = WideWorldShelf()
    @State private var hasOpened = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0

    private static let ringHeight = 270.0

    private var isOnTop: Bool {
        if router.section == section, case .wideWorldPlaces? = router.paths[section]?.last { true } else { false }
    }

    private var section: AppSection { stackSection ?? router.section }

    var body: some View {
        let places = session.wideWorld.places
        // A plain class: its pipeline has to be there before the first ring is made.
        let _ = shelf.pipeline = session.pipeline
        GeometryReader { geometry in
            let columns = geometry.size.width > 700 ? 2 : 1
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("all places").font(.system(size: titleSize, weight: .ultraLight))
                            .accessibilityAddTraits(.isHeader)
                        Text(WideWorldRules.countLine(places))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 34) {
                        ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                            world(place, index: index, count: places.count)
                        }
                    }
                    .padding(.top, 8).padding(.bottom, 54)
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y } action: { _, _ in shelf.update() }
                // Not `onAppear`: opened from Home, a photo already covers this page when it is made.
                .onChange(of: isOnTop, initial: true) {
                    guard isOnTop else { return }
                    if !hasOpened, let current, places.first?.id != current { proxy.scrollTo(current, anchor: .center) }
                    hasOpened = true
                    if let journey = router.wideWorldJourney, journey.isOut { Task { await land(journey, proxy: proxy) } }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .foregroundStyle(.white)
        .background {
            WideWorldBackdrop(shelf: shelf).ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: reduceMotion, initial: true) { shelf.stands = reduceMotion }
    }

    private func world(_ place: Asset, index: Int, count: Int) -> some View {
        let month = LocalClock.string(place.localDate, .monthLongYear)
        let name = WideWorldRules.placeName(place)
        return Button { open(place) } label: {
            VStack(spacing: 4) {
                WideWorldRing(asset: place, shelf: shelf).frame(height: Self.ringHeight)
                Text(name ?? month)
                    .font(.system(size: 28, weight: .ultraLight)).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 8) {
                    if name != nil { Text(month).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8)) }
                    if place.isPhotoSphere { MediaBadge { Image(systemName: "rotate.3d"); Text("360°") }.fixedSize() }
                }
                .frame(minHeight: 24)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WideWorldRules.label(for: place, monthYear: month, index: index, count: count))
        .accessibilityHint("Stands inside this photo")
        .accessibilityAddTraits(.isButton)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            BackOrb()
            Spacer()
            TimelineOrb { router.push(.allPhotos, in: section) }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color(hex: 0x060812).opacity(0.92)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -46).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }

    // MARK: In and out

    private func open(_ place: Asset) {
        // A second tap while the page is leaving.
        guard case .wideWorldPlaces? = router.paths[section]?.last else { return }
        Haptics.tap()
        let route = Route.wideWorld(assetID: place.id, startsInside: true)
        guard !reduceMotion, let ring = shelf.ring(for: place.id), let window = ring.window, let lent = ring.lend() else {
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

    /// Waits for the shelf to be in place, then lets the photo shrink into its ring.
    private func land(_ journey: WideWorldJourney, proxy: ScrollViewProxy) async {
        guard let id = journey.assetID else { return journey.finish() }
        var last: Double?
        for attempt in 0..<50 {
            try? await Task.sleep(for: .milliseconds(16))
            guard let ring = shelf.ring(for: id), let window = ring.window, let landing = ring.landing,
                  window.bounds.insetBy(dx: 0, dy: 60).contains(landing.ring.center) else {
                // Another place than the one it left from.
                if attempt == 5 { proxy.scrollTo(id, anchor: .center) }
                continue
            }
            ring.waits = true
            if landing.ring.center.y == last {
                return journey.land({ [weak ring] in ring?.landing }, arrived: { [weak ring] in
                    ring?.waits = false
                    ring?.draw()
                })
            }
            last = landing.ring.center.y
        }
        shelf.ring(for: id)?.waits = false
        journey.finish()
    }
}

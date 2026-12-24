import SwiftUI

/// Every panorama and 360° photo, newest first, each as wide as the page so the whole photo shows. Pushed from the
/// Wide world page; a tap goes back to that page, inside the photo.
/// Spec: `docs/spells/wide-world.md`, "All places".
struct WideWorldPlacesView: View {
    /// The photo the page shows, marked here and scrolled to.
    let current: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.displayScale) private var displayScale
    /// Where the current photo's card is, for the photo flying in from the page.
    @State private var landing = PhotoFlightAnchor()
    /// The current photo's card is empty while its photo is on the way.
    @State private var waiting = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0

    private static let widest = 820.0
    private static let cornerRadius = 22.0

    private var places: [Asset] { session.wideWorld.places }
    private var section: AppSection { stackSection ?? router.section }

    var body: some View {
        let places = places
        GeometryReader { geometry in
            let width = max(1, min(geometry.size.width - 32, Self.widest))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("all places").font(.system(size: titleSize, weight: .ultraLight))
                                .accessibilityAddTraits(.isHeader)
                            Text(WideWorldRules.countLine(places))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                        }
                        ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                            card(place, index: index, count: places.count, width: width)
                        }
                    }
                    .frame(width: width)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12).padding(.bottom, 54)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    guard let current else { return }
                    // The first one is on screen anyway, under the title.
                    if places.first?.id != current { proxy.scrollTo(current, anchor: .center) }
                    if let flight = router.takePhotoFlight(for: current) {
                        waiting = true
                        Task { await land(flight) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0x0B1626), Color(hex: 0x060812)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Waits for the list to be in place, then lets the photo fly into its card.
    private func land(_ flight: PhotoFlight) async {
        var last: CGRect?
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(16))
            guard let view = landing.view, let window = view.window, !view.bounds.isEmpty else { continue }
            let frame = view.convert(view.bounds, to: window)
            if frame == last, frame.intersects(window.bounds) {
                return flight.land(on: view, cornerRadius: Self.cornerRadius) { waiting = $0 }
            }
            last = frame
        }
        waiting = false
        flight.giveUp()
    }

    private func card(_ place: Asset, index: Int, count: Int, width: Double) -> some View {
        let month = LocalClock.string(place.localDate, .monthLongYear)
        let name = WideWorldRules.placeName(place)
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        let isCurrent = place.id == current
        return Button {
            Haptics.tap()
            router.standInside(place.id, in: section)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                AssetImage(id: place.id, thumbhash: place.thumbhash, size: .preview,
                           maxPixel: Int((width * displayScale).rounded(.up)), progressive: true)
                    .frame(width: width, height: max(64, width / max(1, place.ratio)))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.white.opacity(isCurrent ? 1 : 0.2), lineWidth: isCurrent ? 2 : 1))
                    .overlay(alignment: .topLeading) {
                        if place.isPhotoSphere {
                            MediaBadge { Image(systemName: "rotate.3d"); Text("360°") }.padding(10)
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 13, y: 10)
                    .opacity(isCurrent && waiting ? 0 : 1)
                    .background { if isCurrent { PhotoFlightAnchorView(anchor: landing) } }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name ?? month).font(.callout.weight(.heavy))
                    Spacer(minLength: 0)
                    if name != nil {
                        Text(month).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WideWorldRules.label(for: place, monthYear: month, index: index, count: count))
        .accessibilityHint("Stands inside this photo")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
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
}

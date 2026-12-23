import SwiftUI

/// The Trips spell, showing the trip that ended last. In the Bento: the trip's pop-up map, turning slowly as if on a stand. The Book keeps the older art,
/// a route over a dark map shape. Opens the trip's page.
struct LastTripCard: View {
    let size: SpellTileSize
    let trip: SavedTrip
    /// The trip's located assets, oldest first.
    let assets: [Asset]
    /// Photos spread along the route (see `Spells.tripPhotos`).
    let photos: [Asset]
    let story: TripStory.Saved?
    let scene: TripScene?
    let today: Date
    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        if !bookArt, let story, let scene {
            TripPopUpCard(size: size, story: story, scene: scene, today: today)
        } else {
            TripRouteCard(size: size, trip: trip, assets: assets, photos: photos, photoCount: story?.photoCount)
        }
    }
}

/// The Bento tile: a piece of paper map with some of the days standing on it.
private struct TripPopUpCard: View {
    let size: SpellTileSize
    let story: TripStory.Saved
    let scene: TripScene
    let today: Date

    @Environment(Router.self) private var router
    @Environment(\.castSpell) private var cast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false

    private var line: String { SpellSubtitle.tripLine(story, today: today) }
    /// The photo that fills the small tile: the cover of the day with the most photos.
    private var photo: Asset? { story.days.filter { $0.cover != nil }.max { $0.assets.count < $1.assets.count }?.cover }
    private var turns: Bool { onScreen && scenePhase == .active && router.viewer == nil && !reduceMotion }

    var body: some View {
        Button {
            cast(.lastTrip)
        } label: {
            SpellCardShell(size: size, glass: size != .small || photo == nil) {
                switch size {
                case .large:
                    map(width: 236, days: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .offset(y: -10)
                        // The title stays readable where the paper reaches under it.
                        .overlay {
                            LinearGradient(stops: [.init(color: .black.opacity(0.75), location: 0), .init(color: .clear, location: 0.62)],
                                           startPoint: .bottomLeading, endPoint: .topTrailing)
                        }
                        .overlay(alignment: .bottomLeading) { titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16) }
                case .wide:
                    // The map takes what the title leaves, which isn't much on a narrow iPad tile.
                    GeometryReader { g in
                        map(width: min(170, max(90, g.size.width - 148)), days: 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .padding(.trailing, 8)
                            .offset(y: 6)
                    }
                        .overlay(alignment: .leading) { titleBlock(.headline).padding(.leading, 18) }
                case .small:
                    Group {
                        if let photo {
                            AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .preview, progressive: true)
                                .overlay { SpellPhotoShade() }
                        } else {
                            map(width: 142, days: 2)
                        }
                    }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .overlay(alignment: .bottomLeading) { titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12) }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)\(SpellID.lastTrip.title): \(line), \(SpellSubtitle.photoCount(story.photoCount))")
        .accessibilityHint("Opens your trips")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.2) { onScreen = $0 }
        .onDisappear { onScreen = false }
    }

    private func map(width: CGFloat, days: Int) -> some View {
        let shown = scene.busiest(days)
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !turns)) { context in
            let swing = reduceMotion ? 0 : 12 * sin(context.date.timeIntervalSinceReferenceDate * 0.6)
            TripBoardView(scene: scene, width: width, degrees: 8 + swing, shown: shown, pinScale: size == .large ? 0.85 : 1.1)
        }
    }

    private func titleBlock(_ titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(line).tabular() } icon: { Image(systemName: SpellLore.emblem(.lastTrip)) }
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.lastTrip.title).font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
            if size == .large {
                Text(SpellSubtitle.photoCount(story.photoCount)).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }
}

/// The route drawn over a dark map shape with three photos along it and a pulsing pin at the end.
private struct TripRouteCard: View {
    let size: SpellTileSize
    let trip: SavedTrip
    /// The trip's located assets, oldest first.
    let assets: [Asset]
    /// Photos spread along the route (see `Spells.tripPhotos`).
    let photos: [Asset]
    let photoCount: Int?
    @Environment(Session.self) private var session
    @Environment(\.castSpell) private var cast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 0

    private var summary: String { SpellSubtitle.lastTrip(trip, photos: photoCount) }

    var body: some View {
        Button {
            cast(.lastTrip)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    HStack(spacing: 12) {
                        titleBlock(nameFont: .title3, lines: 2).padding(.top, size.chipClearance)
                        Spacer(minLength: 0)
                        map.frame(width: 168, height: 172)
                    }
                    .padding(.leading, 18).padding(.trailing, 14)
                case .wide:
                    HStack(spacing: 12) {
                        titleBlock(nameFont: .headline, lines: 1)
                        Spacer(minLength: 0)
                        map.frame(width: 168, height: 80)
                    }
                    .padding(.leading, 18).padding(.trailing, 12)
                case .small:
                    VStack(alignment: .leading, spacing: 8) {
                        map.frame(maxWidth: .infinity).frame(height: 72)
                        titleBlock(nameFont: .subheadline, lines: 1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)\(SpellID.lastTrip.title): \(trip.name), \(summary)")
        .accessibilityHint("Opens your trips")
        .accessibilityAddTraits(.isButton)
        .onAppear {
            drawn = reduceMotion ? 1 : 0
            withAnimation(.easeInOut(duration: 2.2).delay(0.4)) { drawn = 1 }
        }
    }

    private func titleBlock(nameFont: Font, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if size != .small {
                Text(SpellID.lastTrip.title).font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            Text(trip.name).font(nameFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white).lineLimit(lines).minimumScaleFactor(0.8)
            Text(summary).font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(size == .large ? 3 : 1).minimumScaleFactor(0.8).tabular()
        }
    }

    private var map: some View {
        GeometryReader { g in
            let inset: CGFloat = 20
            let coords = assets.compactMap(Spells.geoPoint)
            let pts = Spells.routePoints(assets, in: g.size, inset: inset)
            let projection = Spells.RouteProjection(points: coords, size: g.size, inset: inset)
            ZStack {
                MapBackdrop()
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f)
                    for q in pts.dropFirst() { p.addLine(to: q) }
                }
                .trim(from: 0, to: drawn)
                .stroke(session.ambient.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .shadow(color: session.ambient.accent.opacity(0.7), radius: 5)
                if coords.count >= 2, size != .small {
                    ForEach(photos) { a in
                        if let c = Spells.geoPoint(a) {
                            AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                                .frame(width: 30, height: 30)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                                .position(projection.point(c))
                        }
                    }
                }
                if let last = pts.last {
                    Circle().fill(session.ambient.accent).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .pulse(color: session.ambient.accent)
                        .position(last)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A dark, abstract map: a faint graticule and a few land masses. It is not a real map, only a stage for the route.
private struct MapBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: 0x16232B), Color(hex: 0x0B1217)]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            var grid = Path()
            for x in stride(from: size.width / 5, to: size.width, by: size.width / 5) { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: size.height / 4, to: size.height, by: size.height / 4) { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)) }
            ctx.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 0.5)
            let land = Color.white.opacity(0.07)
            ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.05, y: size.height * 0.22, width: size.width * 0.55, height: size.height * 0.62)), with: .color(land))
            ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.5, y: size.height * 0.05, width: size.width * 0.5, height: size.height * 0.5)), with: .color(land))
            ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.62, y: size.height * 0.6, width: size.width * 0.3, height: size.height * 0.34)), with: .color(land))
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// The tile before the first trip: a blank map waiting for a photo. Opens Add a trip.
struct EmptyTripCard: View {
    let size: SpellTileSize
    /// Trips the app can suggest.
    let choices: Int
    @Environment(\.castSpell) private var cast
    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        Button { cast(.lastTrip) } label: {
            SpellCardShell(size: size) {
                if bookArt {
                    // The book page has the words already.
                    BlankTripSheet(width: 220).frame(maxWidth: .infinity)
                } else {
                    switch size {
                    case .large:
                        BlankTripSheet(width: 226)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .offset(y: -10)
                            .overlay {
                                LinearGradient(stops: [.init(color: .black.opacity(0.75), location: 0), .init(color: .clear, location: 0.62)],
                                               startPoint: .bottomLeading, endPoint: .topTrailing)
                            }
                            .overlay(alignment: .bottomLeading) { titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16) }
                    case .wide:
                        GeometryReader { g in
                            BlankTripSheet(width: min(136, max(80, g.size.width - 190)))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                                .padding(.trailing, 8)
                                .offset(y: 6)
                        }
                        .overlay(alignment: .leading) { titleBlock(.headline).padding(.leading, 18) }
                    case .small:
                        BlankTripSheet(width: 140)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .overlay(alignment: .bottomLeading) { titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)\(SpellID.lastTrip.title): add your first trip")
        .accessibilityAddTraits(.isButton)
    }

    private func titleBlock(_ titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("No trips yet", systemImage: SpellLore.emblem(.lastTrip))
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text("Add your first trip").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
            if size == .large, choices > 0 {
                Text("\(choices) \(choices == 1 ? "place" : "places") to choose from")
                    .font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }
}

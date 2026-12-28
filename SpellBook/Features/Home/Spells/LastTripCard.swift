import SwiftUI

/// The Trips spell, showing the trip that ended last: its pop-up map, turning slowly as if on a stand, with some
/// of the days standing on it. Opens the trip's page.
struct LastTripCard: View {
    let size: SpellTileSize
    let story: TripStory.Saved
    let scene: TripScene
    let today: Date

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.spellTileFills) private var fills
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var onScreen = false
    @State private var tile = SpellTile()

    private var line: String { SpellSubtitle.tripLine(story, today: today) }
    /// The photo that fills the small tile: the one that stands on the trip's map among all trips.
    private var photo: Asset? { scene.busiest(1).first?.cover ?? busiestDay }
    private var busiestDay: Asset? {
        story.days.filter { $0.cover != nil }.max { $0.assets.count < $1.assets.count }?.cover
    }
    private var turns: Bool { onScreen && scenePhase == .active && router.viewer == nil && !reduceMotion }

    var body: some View {
        let _ = describeTile()
        Button(action: open) {
            SpellCardShell(size: size, glass: size != .small || photo == nil) {
                switch size {
                case .large:
                    Group {
                        if fills {
                            // The map grows with a big spot.
                            GeometryReader { g in
                                map(width: max(236, min(g.size.width * 0.68, g.size.height)))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            }
                        } else {
                            map(width: 236)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        }
                    }
                    .offset(y: -10)
                    .overlay { words }
                case .wide:
                    // The map takes what the title leaves, which isn't much on a narrow iPad tile.
                    GeometryReader { g in
                        map(width: min(170, max(90, g.size.width - 148)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .padding(.trailing, 8)
                            .offset(y: 6)
                    }
                    .overlay { words }
                case .small:
                    Group {
                        if let photo {
                            AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .preview, progressive: true)
                        } else {
                            map(width: 142)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .overlay { words }
                }
            }
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .lastTrip, isWhole: showsPhoto)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SpellID.lastTrip.title): \(line), \(SpellSubtitle.photoCount(story.photoCount))")
        .accessibilityHint("Opens your trips")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.2) { onScreen = $0 }
        .onDisappear { onScreen = false }
    }

    private func map(width: CGFloat) -> some View {
        let shown = scene.busiest(days)
        return RestingTimeline(minimumInterval: 1.0 / 30, paused: !turns) { time in
            let swing = reduceMotion ? 0 : 12 * sin(time * 0.6)
            let _ = remember(turn: 8 + swing)
            TripBoardView(scene: scene, width: width, degrees: 8 + swing, shown: shown, pinScale: pinScale)
        }
        // The map is on its way to the page or back.
        .opacity(router.tileSceneAway == .lastTrip ? 0 : 1)
        .background { PhotoFlightAnchorView(anchor: tile.anchor) }
    }

    private var showsPhoto: Bool { size == .small && photo != nil }
    private var days: Int { size == .large ? 4 : size == .wide ? 3 : 2 }
    private var pinScale: CGFloat { size == .large ? 0.85 : 1.1 }

    private func remember(turn: Double) { tile.turn = turn }

    // MARK: To the page

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile() {
        tile.cover = AnyView(words)
        tile.anchor.cornerRadius = size.radius
        tile.trip =
            showsPhoto ? nil : .init(scene: scene, days: days, pinScale: pinScale, corner: size.radius)
        guard showsPhoto, let photo else {
            tile.anchor.refresh = nil
            tile.anchor.pose = nil
            return
        }
        let anchor = tile.anchor
        anchor.refresh = { [weak anchor, pipeline = session.pipeline] in
            guard let anchor, let view = anchor.view, let image = pipeline.bestCached(photo.id) else { return }
            anchor.pose = PhotoFlightPose(
                assetID: photo.id, image: image, frame: SpinProjector.fillRect(image: image.size, in: view.bounds))
        }
    }

    /// The trip on the tile takes its place among all trips: its map, or on the small tile its photo.
    private func open() {
        guard router.paths[.home]?.last != .trips else { return }
        Haptics.tap()
        router.tripPicture = (story.trip.id, scene)
        router.open(outOf: padHoleObject) {
            if showsPhoto { return router.open(.trips, from: tile) }
            router.open(.trips, of: .lastTrip, from: tile) {
                TripFlightScene(tile: tile, session: session, app: app)
            }
        }
    }

    /// What lies over the map or the photo. The title stays readable where the paper reaches under it.
    @ViewBuilder private var words: some View {
        switch size {
        case .large:
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.75), location: 0),
                    .init(color: .clear, location: 0.62),
                ],
                startPoint: .bottomLeading, endPoint: .topTrailing
            )
            .overlay(alignment: .bottomLeading) { titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16) }
        case .wide:
            Color.clear.overlay(alignment: .leading) { titleBlock(.headline).padding(.leading, 18) }
        case .small:
            ZStack { if photo != nil { SpellPhotoShade() } else { Color.clear } }
                .overlay(alignment: .bottomLeading) {
                    titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12)
                }
        }
    }

    private func titleBlock(_ titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(line).tabular()
            } icon: {
                Image(systemName: SpellLore.emblem(.lastTrip))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.lastTrip.title).font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            if size == .large {
                Text(SpellSubtitle.photoCount(story.photoCount)).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    .tabular()
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }
}

/// The tile before the first trip: a blank map waiting for a photo. Opens Add a trip.
struct EmptyTripCard: View {
    let size: SpellTileSize
    /// Trips the app can suggest.
    let choices: Int
    @Environment(\.castSpell) private var cast
    @Environment(Router.self) private var router
    @Environment(\.padHoleObject) private var padHoleObject

    var body: some View {
        Button {
            router.open(outOf: padHoleObject) { cast(.lastTrip) }
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    BlankTripSheet(width: 226)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .offset(y: -10)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(0.75), location: 0),
                                    .init(color: .clear, location: 0.62),
                                ],
                                startPoint: .bottomLeading, endPoint: .topTrailing)
                        }
                        .overlay(alignment: .bottomLeading) {
                            titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16)
                        }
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
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .overlay(alignment: .bottomLeading) {
                            titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12)
                        }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SpellID.lastTrip.title): add your first trip")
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

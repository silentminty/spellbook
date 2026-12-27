import SwiftUI

/// Every trip as a small pop-up map, by year, newest first. The Trips spell opens here; a map opens its trip.
struct TripsShelfView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var library: TripSuggestions.Library?
    @State private var generation = 0
    @State private var scenes: [UUID: TripScene] = [:]
    @State private var adding = false
    /// A trip the app noticed since the last one you added.
    @State private var noticed: TripChoice?
    @State private var checking: SavedTrip?
    @State private var error: String?
    @State private var width: CGFloat = 0
    /// The rows on screen, and the year that was just picked in the bottom bar.
    @State private var visible: Set<String> = []
    @State private var jumped: Int?
    /// Where the trip on the Home tile lies here, and the photo standing on it.
    @State private var mapAnchor = PhotoFlightAnchor()
    @State private var photoAnchor = PhotoFlightAnchor()
    @Environment(AppModel.self) private var app

    private struct Request: Equatable {
        let ready: Bool
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
    }
    private struct ScenesKey: Equatable {
        let generation: Int
        let saved: [SavedTrip]
    }
    private struct NoticeKey: Equatable {
        let generation: Int
        let saved: [SavedTrip]
        let hidden: Set<String>
    }

    private var columns: Int { typeSize.isAccessibilitySize ? 1 : max(2, Int(width / 230)) }

    var body: some View {
        let saved = session.trips.trips
        let request = Request(
            ready: session.library.state == .ready, revision: session.library.revision,
            removed: session.actions.removedIDs, favorites: session.actions.favoriteOverrides)
        let shelf = TripShelf(saved, columns: columns)
        ScrollViewReader { proxy in
            ZStack {
                if !saved.isEmpty {
                    page(shelf)
                } else if let library {
                    TripChooser(generation: generation, library: library, open: open)
                } else {
                    ProgressView().accessibilityLabel("Loading trips")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(shelf, proxy: proxy) }
            // Coming back from another trip than the one opened here.
            .onChange(of: session.trips.opened) { _, id in
                if let id, let row = shelf.row(of: id), !visible.contains(row) { proxy.scrollTo(row, anchor: .center) }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .background {
            ZStack {
                AmbientBackground()
                RadialGradient(
                    colors: [Color(hex: 0x1D6470).opacity(0.6), .clear], center: UnitPoint(x: 0.5, y: 0.3),
                    startRadius: 0, endRadius: 420)
            }
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .task(id: request) {
            guard request.ready else { return }
            let index = await session.libraryForTrips()
            guard !Task.isCancelled else { return }
            library = index
            generation += 1
        }
        .task { session.library.catchUp() }
        .onAppear {
            router.tileSceneFlight?.arrive(at: mapAnchor)
            describePhoto()
            router.tileFlight?.arrive(at: photoAnchor)
        }
        .task(id: ScenesKey(generation: generation, saved: saved)) { await makeScenes(saved) }
        .task(id: NoticeKey(generation: generation, saved: saved, hidden: session.trips.hiddenSuggestions)) {
            await notice()
        }
        .sheet(isPresented: $adding) {
            if let library { TripChooser(generation: generation, library: library, isSheet: true, open: open) }
        }
        .sheet(item: $checking) { trip in
            if let library {
                TripEditor(trip: trip, editing: false, generation: generation, library: library, open: open)
            }
        }
        .alert(
            "Couldn’t change the trips", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
        ) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .onDisappear {
            // Still there under a trip's page.
            if !router.paths.values.contains(where: { $0.contains(.trips) }) { session.releaseTripLibrary() }
        }
    }

    private func page(_ shelf: TripShelf) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                heading(shelf)
                ForEach(shelf.rows) { row in
                    switch row.content {
                    case .year(let year):
                        Text(verbatim: String(year)).titleStyle(30).accessibilityAddTraits(.isHeader).padding(.top, 8)
                    case .trips(let trips):
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(trips) { cell($0) }
                            // A row that isn't full keeps the size of the maps.
                            ForEach(trips.count..<max(trips.count, columns), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.3) { visible = Set($0) }
        .onScrollPhaseChange { _, phase in if phase == .interacting { jumped = nil } }
    }

    private func heading(_ shelf: TripShelf) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Trips").titleStyle(46).accessibilityAddTraits(.isHeader)
            Text(shelf.summary).font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
            if let noticed { noticeLine(noticed).padding(.top, 10) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemName: "plus", label: "Add a trip") { adding = true }.disabled(library == nil)
        }
    }

    private func cell(_ trip: SavedTrip) -> some View {
        let last = session.trips.opened == trip.id
        let pictured = router.tripPicture.flatMap { $0.tripID == trip.id ? $0 : nil }
        let mapWidth = max(1, (width - 40 - 14 * CGFloat(columns - 1)) / CGFloat(columns))
        return Button {
            Haptics.tick()
            open(trip.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                ZStack {
                    if let scene = scenes[trip.id] ?? pictured?.scene {
                        let stands = scene.busiest(1)
                        TripBoardView(
                            scene: scene, width: mapWidth, degrees: TripFlightScene.shelfDegrees, shown: stands,
                            pinScale: TripFlightScene.shelfPinScale,
                            landing: pictured == nil
                                ? nil
                                : stands.first.map {
                                    ($0.id, photoAnchor, router.tilePhotoAway == $0.cover.id)
                                }
                        )
                        // It is on its way from or to the Home tile.
                        .opacity(pictured != nil && router.tileSceneAway == .lastTrip ? 0 : 1)
                        .background { if pictured != nil { PhotoFlightAnchorView(anchor: mapAnchor) } }
                        .transition(.opacity)
                    }
                }
                // Room for the photo, which stands above the map.
                .frame(width: mapWidth, height: mapWidth * 0.86, alignment: .bottom)
                HStack(spacing: 6) {
                    if last { Capsule().fill(Color(hex: 0xF0935A)).frame(width: 4, height: 14) }
                    Text(trip.name).font(.callout.weight(.heavy)).foregroundStyle(.white).lineLimit(1)
                }
                Text(
                    "\(LocalClock.dayRange(start: trip.start, end: trip.end, showsYear: false)) · \(trip.days) \(trip.days == 1 ? "day" : "days")"
                )
                .font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular().lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trip.name), \(trip.label)")
        .accessibilityValue(last ? "Opened last" : "")
        .accessibilityAddTraits(.isButton)
    }

    /// "Been somewhere? Porto, Aug 10–12"
    private func noticeLine(_ choice: TripChoice) -> some View {
        let trip = SavedTrip(name: choice.name, startDay: choice.suggestion.startDay, endDay: choice.suggestion.endDay)
        let dates = LocalClock.dayRange(start: trip.start, end: trip.end, showsYear: false)
        return HStack(spacing: 0) {
            Button {
                checking = trip
            } label: {
                Text("Been somewhere? \(Text("\(choice.name), \(dates)").fontWeight(.bold).foregroundStyle(.white))")
                    .font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(2)
                    .frame(minHeight: Tokens.tapTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Checks this trip before adding it")
            Button {
                do { try session.trips.hideSuggestion(choice.id) } catch { self.error = error.localizedDescription }
            } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Tokens.textSecondary)
                    .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Don’t suggest \(choice.name)")
            Spacer(minLength: 0)
        }
        .padding(.vertical, -8)
    }

    // MARK: Bottom bar

    private func bottomBar(_ shelf: TripShelf, proxy: ScrollViewProxy) -> some View {
        let current = jumped ?? shelf.year(showing: visible)
        return HStack(spacing: 10) {
            BackOrb(action: backAction)
            if shelf.years.count > 1 {
                YearBar(years: shelf.years, current: current, ink: Color(hex: 0x0B2830)) { year in
                    jumped = year
                    withAnimation(reduceMotion ? nil : Motion.snappy) {
                        proxy.scrollTo(TripShelf.id(of: year), anchor: .top)
                    }
                }
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    // MARK: From and to the Home tile

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home, router.tripPicture != nil else { return nil }
        return { backToTile() }
    }

    private func backToTile() {
        let tile = router.tile(of: .lastTrip)
        if tile?.trip == nil {
            describePhoto()
            return router.leave(tile, from: photoAnchor, reduceMotion: reduceMotion)
        }
        router.leave(.lastTrip, from: mapAnchor, reduceMotion: reduceMotion) {
            TripFlightScene(tile: $0, session: session, app: app)
        }
    }

    /// What the photo's flight needs to know about the one standing on the tile's trip.
    private func describePhoto() {
        guard let cover = router.tripPicture?.scene.busiest(1).first?.cover else { return }
        photoAnchor.refresh = { [weak photoAnchor, pipeline = session.pipeline] in
            guard let photoAnchor, let view = photoAnchor.view, let window = view.window,
                let image = pipeline.bestCached(cover.id)
            else { return }
            let scale = view.convert(view.bounds, to: window).width / max(1, view.bounds.width)
            photoAnchor.cornerRadius = 6 * scale
            photoAnchor.pose = PhotoFlightPose(
                assetID: cover.id, image: image, frame: SpinProjector.fillRect(image: image.size, in: view.bounds))
        }
    }

    // MARK: Data

    private func open(_ id: UUID) {
        adding = false
        checking = nil
        router.push(.lastTrip(tripID: id), in: stackSection)
    }

    private func makeScenes(_ saved: [SavedTrip]) async {
        guard let library else { return }
        let made = await Task.detached {
            var made: [UUID: TripScene] = [:]
            for trip in saved {
                guard !Task.isCancelled else { break }
                made[trip.id] = TripScene.whole(await TripStory.build(trip, library: library))
            }
            return made
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(Motion.fade) { scenes = made }
    }

    /// Looks for a trip after the last one you added. Never while you have none: the page suggests them all then.
    private func notice() async {
        guard let library, let last = session.trips.last else { noticed = nil; return }
        let saved = session.trips.trips, hidden = session.trips.hiddenSuggestions
        let today = LocalClock.dayKey(SpellDeckView.today())
        let states = await session.placeStates.knownStates
        let found = await TripSuggestions.suggestions(in: library, saved: saved, states: states).first {
            $0.startDay > last.endDay && $0.endDay <= today
                && !TripSuggestions.isHidden(startDay: $0.startDay, endDay: $0.endDay, hidden: hidden)
        }
        guard !Task.isCancelled else { return }
        guard let found else { withAnimation(Motion.fade) { noticed = nil }; return }
        let choice = await TripChoice(found, states: states).resolving(session.placeStates)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.fade) { noticed = choice }
    }
}

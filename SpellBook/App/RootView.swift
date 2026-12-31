import SwiftUI

/// Compact windows use the dial. Regular windows push every page from Home.
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()
    @State private var update: WhatsNew.History?
    @Namespace private var zoomNS

    private var regularWidth: Bool { hSize == .regular }

    private var readyForUpdate: Bool {
        app.pendingUpdate != nil && update == nil && scenePhase == .active
            && router.showsRoot(of: .home) && !router.arrangingHome
    }

    /// Never while Echoes is put away, so it doesn't listen to any recordings.
    private var homeReadyForEchoes: Bool {
        !SpellID.shelved.contains(.play) && scenePhase == .active && router.section == .home
            && (router.paths[.home] ?? []).isEmpty
            && !router.showSearch && router.viewer == nil && session.library.state == .ready
            && session.library.hasFreshCompleteTimeline && !session.timeline.isLoadingList
    }

    var body: some View {
        Group {
            if regularWidth {
                PadRootView()
            } else {
                PhoneRootView()
            }
        }
        .background {
            // Keep the shortcut mounted while a page covers Home.
            if !router.showSearch && (UIDevice.current.userInterfaceIdiom == .pad || regularWidth) {
                Button("Search") { router.openSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(router.arrangingHome || update != nil)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .environment(router)
        .environment(\.zoomNamespace, zoomNS)
        .overlay(alignment: .top) { OfflineBanner() }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, hSize == .regular ? 24 : 96) }
        .fullScreenCover(item: $router.viewer) { req in
            ViewerView(request: req, session: session)
                .environment(router)
                .environment(session)
                .environment(app.ambient)
                .viewerTransition(req, ns: zoomNS)
        }
        .fullScreenCover(isPresented: $router.showSearch) {
            NavigationStack(path: $router.searchPath) {
                SearchView(seed: router.searchSeed, kept: router.searchPage)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
            }
            .environment(\.inSearchStack, true)
            .environment(router)
            .environment(session)
            .environment(app.ambient)
            .environment(\.zoomNamespace, zoomNS)
            .fullScreenCover(item: $router.searchViewer) {
                req in
                ViewerView(request: req, session: session)
                    .environment(router)
                    .environment(session)
                    .environment(app.ambient)
                    .viewerTransition(req, ns: zoomNS)
            }
        }
        .sheet(item: $update) { history in
            WhatsNewSheet(history: history)
                .environment(router)
                .environment(session)
                .environment(app.ambient)
        }
        .task(id: readyForUpdate) {
            guard readyForUpdate else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled, readyForUpdate, app.session === session else { return }
            update = app.takeUpdate()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            session.echoes.setActive(phase == .active)
            if phase == .background { session.echoes.enteredBackground() }
        }
        .task(id: homeReadyForEchoes) {
            guard homeReadyForEchoes else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard !Task.isCancelled, homeReadyForEchoes else { return }
            session.echoes.homeDidSettle()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                app.renewSamples()
                session.sync?.becameActive()
                Task { await session.refreshOnForeground() }
            } else if phase == .background {
                session.finishSaving()
                router.dropPhotoPicture()
                session.sync?.enteredBackground()
                session.spin.tileOpening = .newDay
                session.atlas.enteredBackground()
                // A page left open keeps its photo, and so does the tile under it.
                if !router.showsByHeart { session.byHeart.tileOpening = .newFavorite }
            }
        }
        .onChange(of: regularWidth, initial: true) { _, wide in
            if wide { router.useHomeStack() }
        }
        .onChange(of: router.showsAtlas) { _, open in
            session.atlas.navigationChanged(isOpen: open)
        }
        .onChange(of: app.network.echoesAccess) { session.echoes.accessChanged() }
        // The network came back or changed (Wi-Fi to cellular, a VPN connecting).
        .onChange(of: app.network.changes) { Task { await session.refreshPhotos(retries: true) } }
        .task {
            #if DEBUG
                if let value = UserDefaults.standard.string(forKey: "debugSection") {
                    router.section = AppSection.restored(value, in: AppSection.phoneBar)
                    if regularWidth { router.useHomeStack() }
                }
                if let q = UserDefaults.standard.string(forKey: "debugSearch") { router.openSearch(q) }
                if let r = UserDefaults.standard.string(forKey: "debugRoute") { debugRoute(r) }
            #endif
            await session.refreshOnForeground()
        }
    }
}

#if DEBUG
    extension RootView {
        /// Simulator testing: -debugRoute viewer|allphotos|daydream|saveddays|savedday|choosephotos|renameday|landing|spin|play|trip|trips|people|yearsago|palette|liveportraits|byheart|allfavorites|atlas|trash|settings|whatsnew|daydreamtest|wideworld|wideworldplaces|photospell
        func debugRoute(_ r: String) {
            if r == "whatsnew" {
                update = app.takeUpdate() ?? WhatsNew.history(for: app.appVersion)
                return
            }
            Task {
                await session.timeline.loadList()
                if let b = session.timeline.buckets.first { await session.timeline.load(b) }
                let assets = session.timeline.loadedAssets
                switch r {
                case "viewer": router.openViewer(assets, at: min(3, max(0, assets.count - 1)), followsTimeline: true)
                case "allphotos": router.push(.allPhotos)
                case "daydream": router.push(.daydream)
                case "saveddays", "savedday", "choosephotos", "renameday":
                    router.push(.daydream)
                    router.push(.savedDays)
                    if r != "saveddays", let day = session.trips.days.first { router.push(.savedDay(day.id)) }
                case "landing":
                    router.push(.daydream)
                    try? await Task.sleep(for: .seconds(6))
                    if let photo = session.daydream.photos.first { withAnimation { router.openAllPhotos(at: photo) } }
                case "spin": router.push(.spin(startSpinning: true))
                case "play": router.push(.play())
                case "trip":
                    let value = UserDefaults.standard.string(forKey: "debugTrip")
                    let id =
                        value.flatMap(UUID.init(uuidString:))
                        ?? session.trips.trips.first {
                            "\($0.startDay)-\($0.endDay)" == value
                        }?.id
                    router.push(.lastTrip(tripID: id))
                case "trips": router.push(.trips)
                case "people": router.push(.people(nil))
                case "yearsago":
                    router.push(.yearsAgoToday(dayKey: LocalClock.dayKey(SpellDeckView.today()), initialYear: nil))
                case "palette": router.push(.palette(year: LocalClock.year(SpellDeckView.today())))
                case "liveportraits": router.push(.livePortraits(assetId: nil))
                case "byheart": router.push(.byHeart())
                case "atlas": router.push(.atlas)
                case "trash": router.push(.trash)
                case "settings": router.push(.settings)
                case "daydreamtest": router.push(.daydreamStats)
                case "wideworld": _ = router.openWideWorld()
                case "wideworldplace":
                    _ = router.openWideWorld()
                    router.push(.wideWorld())
                case "photospell": await openPhotoSpell(among: assets)
                default: break
                }
            }
        }

        /// Opens the spell in -debugSpell (a `SpellID` raw value) at the newest photo of the newest month it fits.
        private func openPhotoSpell(among photos: [Asset]) async {
            let store = session.photoSpells
            let preparing = Task { await store.pageIsOpen() }
            defer { preparing.cancel() }
            let wanted = UserDefaults.standard.string(forKey: "debugSpell").flatMap(SpellID.init(rawValue:))
            for _ in 0..<60 {
                for photo in photos {
                    let spells = store.spells(for: photo, today: SpellDeckView.today())
                    guard let spell = spells.first(where: { $0.spell == wanted }) else { continue }
                    for route in spell.opening.routes { router.push(route) }
                    return
                }
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }
#endif

// MARK: - iPhone

struct PhoneRootView: View {
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visited: Set<AppSection> = [.home]

    private var showsDial: Bool { (router.paths[router.section] ?? []).isEmpty && !router.arrangingHome }

    private var dialSections: [AppSection] {
        DialSections.visible(peopleLoaded: session.people.loaded, namedPeopleCount: session.people.named.count)
    }

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .bottom) {
            ForEach(AppSection.phoneBar) { s in
                if visited.contains(s) {
                    NavigationStack(path: router.path(s)) {
                        SectionRoot(section: s)
                            .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
                    }
                    .environment(\.stackSection, s)
                    .opacity(router.section == s ? 1 : 0)
                    .allowsHitTesting(router.section == s)
                    .accessibilityHidden(router.section != s)
                }
            }
            // The edit bar takes its place while Home is edited.
            if showsDial {
                DialBar(sections: dialSections)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: showsDial)
        .onChange(of: router.section, initial: true) { _, s in visited.insert(s) }
        .onChange(of: dialSections) { _, sections in
            // The current section left the dial (e.g. the last named person was removed).
            let target = DialSections.resolved(current: router.section, visible: sections)
            if target != router.section { router.section = target }
        }
        .task { session.library.ensureLoaded() }
    }
}

/// A section's own page. Its idle motion rests while something covers it: another section, a page pushed over it,
/// the Viewer or search. Pushed pages aren't inside this view, so they keep moving.
struct SectionRoot: View {
    let section: AppSection
    @Environment(Router.self) private var router

    var body: some View {
        page.motionRests(!router.showsRoot(of: section))
    }

    @ViewBuilder private var page: some View {
        switch section {
        case .home: HomeView()
        case .allPhotos: AllPhotosView()
        case .people: PeopleView()
        case .search: SearchView(seed: nil)
        }
    }
}

struct RouteDestination: View {
    let route: Route
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack

    var body: some View {
        destination
            .background { PhotoSwipeBack(route: route) }
            .onGeometryChange(for: Bool.self) { geometry in
                AtlasPage.usesSidePanel(isPad: UIDevice.current.userInterfaceIdiom == .pad, width: geometry.size.width)
            } action: { wide in
                guard wide else { return }
                let section = stackSection ?? router.section
                let path = inSearchStack ? router.searchPath : router.paths[section, default: []]
                guard path.last == route else { return }
                for case .atlasPhotos(let photos) in path {
                    router.closeAtlasPhotos(photos, in: section, inSearchStack: inSearchStack)
                    break
                }
            }
    }

    @ViewBuilder private var destination: some View {
        switch route {
        case .daydream: DaydreamView()
        case .wideWorld(let assetID): WideWorldView(assetID: assetID)
        case .wideWorldPlaces(let current): WideWorldPlacesView(current: current)
        case .savedDays: SavedDaysView()
        case .savedDay(let id): DaydreamView(savedID: id)
        case .play(let id): EchoesRadioView(playsOnOpening: true, initialStationID: id)
        case .echoesSounds: EchoesSoundsView()
        case .daydreamStats: DaydreamStatsView()
        case .echoesPreview: EchoesRadioView(isPreview: true)
        case .people(let id): PeopleView(initialPerson: id, pushed: true)
        case .personYear(let personID, let year, let month, let together):
            PersonYearView(personID: personID, year: year, initialMonth: month, together: together)
        case .trash: TrashView()
        case .settings: SettingsView()
        case .assetGrid(let title, let ids): AssetGridScreen(title: title, ids: ids)
        case .allPhotos: AllPhotosView(pushed: true)
        case .yearsAgoToday(let dayKey, let initialYear, let withThisYear, let photoID):
            YearsCorridorView(
                today: LocalClock.dateFromDayKey(dayKey), initialYear: initialYear, withThisYear: withThisYear,
                photoID: photoID)
        case .palette(let year):
            PaletteView(initialYear: year)
        case .livePortraits(let assetId):
            LivePortraitsView(initialAssetID: assetId)
        case .spin(let startSpinning):
            SpinView(startSpinning: startSpinning)
        case .atlas: AtlasView()
        case .atlasAt(let spot): AtlasView(openingAt: spot)
        case .atlasPhotos(let photos): AtlasPhotosView(route: photos)
        case .byHeart(let opening):
            ByHeartView(opening: opening)
        case .trips: TripsShelfView()
        case .lastTrip(let tripID):
            TripView(initialTripID: tripID)
        case .similar(let page):
            // One page on top of another of these keeps nothing of the one underneath.
            SimilarPhotosView(page: page).id(ObjectIdentifier(page))
        }
    }
}

// MARK: - Shared overlays

struct ToastView: View {
    /// Over the Viewer: only the messages meant for it.
    var isOverViewer = false
    @Environment(Session.self) private var session
    var body: some View {
        if let t = session.actions.toast, !isOverViewer || t.showsOverViewer {
            HStack(spacing: 12) {
                Image(systemName: t.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(t.isError ? Color(hex: 0xFF8A80) : Color(hex: 0x30D158))
                Text(t.message).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                if let title = t.actionTitle, let action = t.action {
                    Button(title) {
                        action()
                        session.actions.toast = nil
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(session.ambient.accent)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .glassCapsule(fill: 0.16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

struct OfflineBanner: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if !app.network.isOnline, app.session?.isSample != true {
            Label("You're offline — showing saved photos", systemImage: "wifi.slash")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .glassCapsule(fill: 0.2)
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// A simple grid of specific assets (Together/Any results, slab photos, clusters).
struct AssetGridScreen: View {
    let title: String
    let ids: [String]
    var preloaded: [Asset]? = nil
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var assets: [Asset] = []

    var body: some View {
        GeometryReader { g in
            let cols = hSize == .regular ? 6 : 3
            let spacing: CGFloat = 4
            let tile = floor((g.size.width - 24 - spacing * CGFloat(cols - 1)) / CGFloat(cols))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title).titleStyle(50).padding(.top, 8)
                    Text("\(visible.count) items").font(.label).foregroundStyle(Tokens.textSecondary)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(tile), spacing: spacing), count: cols),
                        spacing: spacing
                    ) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { i, a in
                            AssetTile(asset: a, size: tile, radius: 12)
                                .onTapGesture { router.openViewer(visible, at: i) }
                                .bloom(index: min(i, 24), step: 0.03)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 40)
            }
        }
        .background(AmbientBackground(intensity: 0.7))
        .task { await load() }
    }

    private var visible: [Asset] { assets.filter { !session.actions.removedIDs.contains($0.id) } }

    private func load() async {
        if let preloaded { assets = preloaded; return }
        var found: [Asset] = []
        var missing: [String] = []
        for id in ids { if let a = session.lookup(id) { found.append(a) } else { missing.append(id) } }
        assets = found
        let client = session.client
        for id in missing.prefix(500) {
            if let dto = try? await client.asset(id) { assets.append(Asset(dto: dto)) }
        }
        assets.sort { $0.fileCreatedAt > $1.fileCreatedAt }
    }
}

private extension View {
    /// The photo grows from where it is on the page, and shrinks back into it.
    @ViewBuilder func viewerTransition(_ req: ViewerRequest, ns: Namespace.ID) -> some View {
        if req.flies { self } else { zoomTransition(req, ns: ns) }
    }

    private func zoomTransition(_ req: ViewerRequest, ns: Namespace.ID) -> some View {
        navigationTransition(.zoom(sourceID: req.zoomID ?? req.photos[safe: req.index]?.id ?? "", in: ns))
    }
}

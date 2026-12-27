import SwiftUI

struct AtlasView: View {
    var isSectionRoot = false
    var savedCamera: CameraStorage? = nil
    /// Where a photo was taken: the page flies down there. Nil opens it at home, or where Home's tile stands.
    var openingAt: AtlasSpot? = nil

    final class CameraStorage {
        var camera: AtlasCamera?
    }

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 48.0

    @State private var heading: Atlas.Heading?
    @State private var headingRevision: Int?
    @State private var titleHeight: CGFloat = 78
    @State private var zoomed = false
    @State private var reset = 0
    @State private var panel: OpenLight?
    @State private var panelPhotos: Atlas.AreaPhotos?
    @State private var panelRevision: Int?
    @State private var source: PhotoSource?
    @State private var openingMarker: AtlasScene.Marker?
    @State private var openingTask: Task<Void, Never>?
    @State private var sceneStorage = SceneStorage()
    @State private var selection = SelectionModel()
    @State private var showsPeople = false
    @State private var peopleHeight: CGFloat = 156
    @State private var appeared = false
    @State private var flightAnchor = PhotoFlightAnchor()

    private struct OpenLight {
        let route: AtlasPhotoRoute
        var marker: AtlasScene.Marker
    }

    private struct PhotoSource {
        let id: UUID
        let frame: CGRect
        var route: AtlasPhotoRoute?
    }

    private struct PanelRequest: Equatable {
        let id: UUID
        let revision: Int
    }

    private final class SceneStorage {
        var view: AtlasScene?
    }

    private var section: AppSection { stackSection ?? router.section }
    private var isOnTop: Bool {
        router.atlasIsOnTop(in: section, isSectionRoot: isSectionRoot, inSearchStack: inSearchStack)
    }

    private var store: AtlasStore { session.atlas }
    private var pageHeading: Atlas.Heading? { headingRevision == store.pageRevision ? heading : nil }
    private var named: [PersonInfo] { session.people.named }
    private var newestDay: Date? {
        if panel == nil { return pageHeading?.newestDay }
        return panelRevision == store.pageRevision ? panelPhotos?.newestDay : nil
    }
    private var openingPlace: GeoPoint? {
        return !isSectionRoot && stackSection == .home && !inSearchStack ? router.atlasTilePlace : nil
    }
    private var panelAnimation: Animation { reduceMotion ? Motion.fade : .easeInOut(duration: 0.30) }

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let wide = AtlasPage.usesSidePanel(
                isPad: UIDevice.current.userInterfaceIdiom == .pad,
                width: geometry.size.width)
            let panelWidth = panel != nil && wide ? AtlasPage.panelWidth : 0
            let peopleLift = showsPeople && !named.isEmpty ? peopleHeight + 8 : 0
            ZStack(alignment: .topLeading) {
                Scene(
                    storage: sceneStorage, savedCamera: savedCamera, library: store.pageLibrary,
                    revision: store.pageRevision, pipeline: session.pipeline,
                    openingPlace: openingPlace, openingAt: openingAt,
                    active: isOnTop && scenePhase == .active && router.viewer == nil && router.searchViewer == nil,
                    homeCenter: store.homeCenter,
                    insets: UIEdgeInsets(
                        top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing),
                    titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver, reset: reset,
                    selected: openingMarker ?? panel?.marker, panelWidth: panelWidth, peopleLift: peopleLift,
                    onHeading: {
                        heading = $0; headingRevision = $1
                    },
                    onZoomed: { value in
                        withAnimation(.easeInOut(duration: 0.2)) { zoomed = value }
                    }, onTapGroup: { open($0, wide: wide) }, onTapEmpty: closeMapOverlays
                )
                .overlay(alignment: .topLeading) {
                    if let source {
                        photoSource(source)
                    }
                }
                .background { PhotoFlightAnchorView(anchor: flightAnchor) }
                .ignoresSafeArea()
                caption
                    .padding(.trailing, panelWidth)
                    .animation(nil, value: reduceMotion ? panelWidth : 0)
            }
            .overlay(alignment: .topTrailing) {
                if zoomed {
                    AtlasWholeEarthOrb {
                        Haptics.tick()
                        closeMapOverlays()
                        reset &+= 1
                    }
                    .padding(.trailing, 16 + panelWidth)
                    .padding(.top, 12)
                    .transition(.opacity)
                    .animation(nil, value: reduceMotion ? panelWidth : 0)
                }
            }
            .overlay(alignment: .bottom) {
                dock
                    .padding(.trailing, panelWidth)
                    .animation(nil, value: reduceMotion ? panelWidth : 0)
            }
            .overlay(alignment: .trailing) {
                if wide, let panel {
                    AtlasPhotoPanel(
                        route: panel.route, photos: panelPhotos, updating: panelRevision != store.pageRevision,
                        selection: selection, close: closeLight
                    )
                    .frame(width: AtlasPage.panelWidth, height: geometry.size.height)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .onChange(of: wide) { closeLight() }
        }
        .background(Color(uiColor: AtlasBackdrop.sky).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .focusedSceneValue(\.selectionModel, panel == nil ? nil : selection)
        .accessibilityAction(.escape) { closeMapOverlays() }
        .task { await session.people.ensureLoaded() }
        .task(id: panel.map { PanelRequest(id: $0.route.id, revision: store.pageRevision) }) {
            if let panel { await loadPanel(panel, revision: store.pageRevision) }
        }
        .onAppear {
            if openingAt == nil { router.tileSceneFlight?.arrive(at: flightAnchor) }
            guard !appeared else { return }
            appeared = true
            // A people filter from another Atlas could hide the photo this page opened for.
            if openingAt != nil { store.clearFilter() }
        }
        .onDisappear { cancelOpening() }
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home, !isSectionRoot, !inSearchStack, openingAt == nil else { return nil }
        return { backToTile() }
    }

    /// The earth shrinks into the tile, whole again if it was looked at up close.
    private func backToTile() {
        cancelOpening()
        let view = sceneStorage.view
        router.leave(.passport, from: flightAnchor, reduceMotion: reduceMotion) { tile in
            guard let view, let center = view.savedCamera?.center else { return nil }
            return AtlasFlightScene(
                backTo: tile, center: center, page: view.window?.snapshotView(afterScreenUpdates: false))
        }
    }

    private func photoSource(_ source: PhotoSource) -> some View {
        let anchor = Color.clear.frame(width: source.frame.width, height: source.frame.height)
        return Group {
            if let zoomNamespace, !reduceMotion {
                anchor.matchedTransitionSource(id: source.id, in: zoomNamespace)
            } else {
                anchor
            }
        }
        .offset(x: source.frame.minX, y: source.frame.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: source.route?.id) {
            // The transition source belongs to the map and is mounted before the photos are pushed.
            guard let route = source.route, self.source?.route == route, !Task.isCancelled, isOnTop else { return }
            self.source?.route = nil
            if inSearchStack {
                router.searchPath.append(.atlasPhotos(route))
            } else {
                router.push(.atlasPhotos(route), in: section)
            }
        }
    }

    private var subtitle: String {
        if let library = store.pageLibrary {
            let ids = store.appliedFilter.ids
            if !ids.isEmpty && !library.isAvailable {
                let names = PeopleNames.joined(ids.compactMap { id in named.first { $0.id == id }?.displayName })
                let who = names.isEmpty ? "these people" : names
                return "No photos of \(who)" + (ids.count > 1 ? " together" : "")
            }
            return pageHeading?.subtitle ?? library.coverage.worldLine
        }
        if case .loading(let progress) = session.library.state {
            return "Reading your library · \(progress.formatted(.percent.precision(.fractionLength(0))))"
        }
        return "Reading your library"
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(pageHeading?.title ?? "atlas")
                .font(.system(size: titleSize, weight: .thin))
                .tracking(-1.5)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color(hex: 0xB9C4E3))
                .contentTransition(.opacity)
        }
        .foregroundStyle(.white)
        .shadow(color: .black, radius: 8)
        .padding(.top, 8)
        .padding(.leading, 22)
        .padding(.trailing, 86)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            titleHeight = $0
        }
        .allowsHitTesting(false)
    }

    private var dock: some View {
        VStack(spacing: 8) {
            if showsPeople && !named.isEmpty {
                AtlasPeoplePanel(
                    people: named, pick: store.peoplePick, pendingPerson: store.pendingPerson,
                    toggle: togglePerson, setOnly: setOnly
                )
                .frame(maxWidth: 480)
                .padding(.horizontal, 12)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    peopleHeight = $0
                }
                .transition(.opacity)
            }
            HStack(spacing: 10) {
                if isSectionRoot {
                    HomeOrb {
                        Haptics.tick()
                        router.go(.home)
                    }
                } else {
                    BackOrb(action: backAction)
                }
                Spacer(minLength: 0)
                if !named.isEmpty {
                    AtlasPeopleButton(people: named, pick: store.peoplePick, expanded: showsPeople) {
                        Haptics.tick()
                        withAnimation(panelAnimation) { showsPeople.toggle() }
                    }
                }
                Spacer(minLength: 0)
                TimelineOrb(label: "All photos") {
                    guard let newestDay else { return }
                    Haptics.tick()
                    router.openAllPhotos(on: newestDay, inSearchStack: inSearchStack)
                }
                .disabled(newestDay == nil)
                .opacity(newestDay == nil ? 0.45 : 1)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, 8)
    }

    private func open(_ group: AtlasScene.TappedGroup, wide: Bool) {
        guard isOnTop, group.revision == store.pageRevision, panel?.marker != group.marker else { return }
        cancelOpening()
        Haptics.tick()
        selection.done()
        withAnimation(panelAnimation) { showsPeople = false }

        let id = UUID()
        let omittingCountry = pageHeading?.isCity == true
        if !wide { source = PhotoSource(id: id, frame: group.frame) }
        openingMarker = group.marker

        openingTask = Task {
            defer {
                if !Task.isCancelled {
                    openingMarker = nil
                    openingTask = nil
                }
            }
            guard let area = try? await group.openArea(), !Task.isCancelled else { return }
            guard isOnTop else { return }
            let photos = AtlasPhotoRoute(
                id: id, area: area, title: group.title, revision: group.revision,
                omittingCountry: omittingCountry)
            if wide {
                withAnimation(panelAnimation) {
                    panelPhotos = nil
                    panelRevision = nil
                    panel = OpenLight(route: photos, marker: group.marker)
                }
            } else {
                source?.route = photos
            }
        }
    }

    private func cancelOpening() {
        openingTask?.cancel()
        openingTask = nil
        openingMarker = nil
        source?.route = nil
    }

    private func closeLight() {
        cancelOpening()
        guard panel != nil else { return }
        selection.done()
        withAnimation(panelAnimation) {
            panel = nil
            panelPhotos = nil
        }
    }

    private func closeMapOverlays() {
        closeLight()
        if showsPeople {
            withAnimation(panelAnimation) { showsPeople = false }
        }
    }

    private func loadPanel(_ opened: OpenLight, revision: Int) async {
        let route = opened.route
        do {
            let latest = try await store.photos(
                in: route.area, openedAt: route.revision, omittingCountry: route.omittingCountry)
            guard !Task.isCancelled, panel?.route.id == route.id, revision == store.pageRevision else { return }
            guard let latest else { closeLight(); return }
            var updated = opened
            if store.pageLibrary?.group(containing: route.area.anchorID, at: AtlasCamera.streetScale) != nil {
                updated.marker = AtlasScene.Marker(assetID: route.area.anchorID, isPhoto: opened.marker.isPhoto)
            } else if store.pageLibrary?.group(containing: opened.marker.assetID, at: AtlasCamera.streetScale) == nil,
                let first = latest.assets.first
            {
                updated.marker = AtlasScene.Marker(assetID: first.id, isPhoto: opened.marker.isPhoto)
            }
            if panelPhotos != nil { selection.done() }
            panelPhotos = latest
            panelRevision = revision
            panel = updated
        } catch {
            // A new revision or a different selection cancels the subtree walk.
        }
    }

    private func togglePerson(_ id: String) {
        Haptics.tick()
        var pick = store.peoplePick
        if pick.ids.contains(id) {
            pick.ids.removeAll { $0 == id }
            applyFilter(pick, anchor: pick.ids.last)
        } else {
            pick.ids.append(id)
            applyFilter(pick, anchor: id)
        }
    }

    private func setOnly(_ only: Bool) {
        guard store.peoplePick.only != only else { return }
        var pick = store.peoplePick
        pick.only = only
        applyFilter(pick, anchor: store.pendingPerson ?? pick.ids.last)
    }

    private func applyFilter(_ pick: PersonTimeline.Together, anchor: String?) {
        let session = session
        store.requestPeopleFilter(pick, anchor: anchor) { [weak session] id in
            // The filter only needs who is in each photo, so it never waits for face boxes.
            try await session?.people.knownTimelineAssets(for: id) ?? []
        } onFailure: { [weak session] error in
            session?.actions.show(
                Toast(message: "Couldn't load photos: \(AssetActions.describe(error))", isError: true))
        }
    }

    private struct Scene: UIViewRepresentable {
        let storage: SceneStorage
        let savedCamera: CameraStorage?
        let library: Atlas.Library?
        let revision: Int
        let pipeline: ImagePipeline
        let openingPlace: GeoPoint?
        let openingAt: AtlasSpot?
        let active: Bool
        let homeCenter: GeoPoint?
        let insets: UIEdgeInsets
        let titleHeight: CGFloat
        let reduceMotion: Bool
        let voiceOver: Bool
        let reset: Int
        let selected: AtlasScene.Marker?
        let panelWidth: CGFloat
        let peopleLift: CGFloat
        let onHeading: (Atlas.Heading?, Int) -> Void
        let onZoomed: (Bool) -> Void
        let onTapGroup: (AtlasScene.TappedGroup) -> Void
        let onTapEmpty: () -> Void

        func makeCoordinator() -> CameraStorage? { savedCamera }

        func makeUIView(context: Context) -> AtlasScene {
            if let view = storage.view { return view }
            let view = AtlasScene(
                pipeline: pipeline, openingPlace: openingPlace, openingAt: openingAt, restoring: savedCamera?.camera)
            storage.view = view
            return view
        }

        func updateUIView(_ view: AtlasScene, context: Context) {
            view.setActive(active)
            view.onHeading = onHeading
            view.onZoomed = onZoomed
            view.onTapGroup = onTapGroup
            view.onTapEmpty = onTapEmpty
            view.update(
                library: library, revision: revision, isPad: UIDevice.current.userInterfaceIdiom == .pad,
                insets: insets, titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver,
                reset: reset,
                homeCenter: homeCenter, selected: selected, panelWidth: panelWidth, peopleLift: peopleLift)
        }

        static func dismantleUIView(_ view: AtlasScene, coordinator: CameraStorage?) {
            view.stop()
            coordinator?.camera = view.savedCamera
            view.onHeading = nil
            view.onZoomed = nil
            view.onTapGroup = nil
            view.onTapEmpty = nil
        }
    }
}

private struct AtlasWholeEarthOrb: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "globe.americas.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Whole earth")
    }
}

import SwiftUI

struct AtlasView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 48.0

    @State private var heading: Atlas.Heading?
    @State private var headingRevision: Int?
    @State private var titleHeight: CGFloat = 78
    @State private var zoomed = false
    @State private var reset = 0
    @State private var light: OpenLight?
    @State private var sheet: Atlas.Sheet?
    @State private var sheetRevision: Int?
    @State private var expanded = false
    @State private var tapGate: UUID?
    @State private var selection = SelectionModel()
    @State private var showsPeople = false
    @State private var peopleHeight: CGFloat = 156
    @State private var peoplePick = PersonTimeline.Together()
    @State private var pendingPerson: String?
    @State private var filterTask: Task<Void, Never>?

    private struct OpenLight {
        let id = UUID()
        let title: String
        let initialGroup: Int
        let initialRevision: Int
        var marker: AtlasScene.Marker
        var source: AtlasScene.TappedGroup?
        var area: Atlas.Library.OpenArea?
    }

    private struct SheetRequest: Equatable {
        let lightID: UUID
        let revision: Int
    }

    private var store: AtlasStore { session.atlas }
    private var pageHeading: Atlas.Heading? { headingRevision == store.pageRevision ? heading : nil }
    private var named: [PersonInfo] { session.people.named }
    private var newestDay: Date? {
        if light == nil { return pageHeading?.newestDay }
        return sheetRevision == store.pageRevision ? sheet?.newestDay : nil
    }
    private var panelAnimation: Animation { reduceMotion ? Motion.fade : .easeInOut(duration: 0.30) }

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let wide = AtlasPage.usesSidePanel(isPad: UIDevice.current.userInterfaceIdiom == .pad,
                                              width: geometry.size.width)
            let panelWidth = light != nil && wide ? AtlasPage.panelWidth : 0
            let peopleLift = showsPeople && !named.isEmpty ? peopleHeight + 8 : 0
            let sheetHeight = light != nil && !wide
                ? AtlasPage.sheetHeight(available: geometry.size.height, dockHeight: DialStyle.height + peopleLift,
                                        expanded: expanded) : 0
            let canExpand = AtlasPage.sheetHeight(available: geometry.size.height, dockHeight: DialStyle.height + peopleLift,
                                                   expanded: true) > sheetHeight
            ZStack(alignment: .topLeading) {
                Scene(library: store.pageLibrary, revision: store.pageRevision, pipeline: session.pipeline,
                      openingPlace: stackSection == .home && !inSearchStack ? router.atlasTilePlace : nil,
                      insets: UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing),
                      titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver, reset: reset,
                      selected: light?.marker, sheetHeight: sheetHeight, panelWidth: panelWidth, peopleLift: peopleLift,
                      onHeading: { heading = $0; headingRevision = $1 }, onZoomed: { value in
                          withAnimation(.easeInOut(duration: 0.2)) { zoomed = value }
                      }, onTapGroup: open, onTapEmpty: closeMapOverlays)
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
                    .allowsHitTesting(tapGate == nil)
                }
            }
            .overlay(alignment: .bottom) {
                dock
                    .padding(.trailing, panelWidth)
                    .padding(.bottom, sheetHeight)
                    .animation(nil, value: reduceMotion ? sheetHeight + panelWidth : 0)
                    .allowsHitTesting(tapGate == nil)
            }
            .overlay(alignment: wide ? .trailing : .bottom) {
                if let light {
                    AtlasPhotoPanel(lightID: light.id, title: light.title, sheet: sheet,
                                    updating: sheetRevision != store.pageRevision, omittingCountry: pageHeading?.isCity == true, wide: wide,
                                    canExpand: canExpand, selection: selection,
                                    expand: expand, close: closeLight)
                        .frame(width: wide ? AtlasPage.panelWidth : nil,
                               height: wide ? geometry.size.height : sheetHeight)
                        .transition(reduceMotion ? .opacity : .move(edge: wide ? .trailing : .bottom).combined(with: .opacity))
                        .animation(nil, value: reduceMotion && expanded)
                        .allowsHitTesting(tapGate == nil)
                }
            }
        }
        .background(Color(uiColor: AtlasBackdrop.sky).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .focusedSceneValue(\.selectionModel, light == nil ? nil : selection)
        .accessibilityAction(.escape) { closeMapOverlays() }
        .task { await session.people.ensureLoaded() }
        .task(id: tapGate) {
            guard let token = tapGate else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled && tapGate == token { tapGate = nil }
        }
        .task(id: light.map { SheetRequest(lightID: $0.id, revision: store.pageRevision) }) {
            if let light { await loadSheet(for: light, revision: store.pageRevision) }
        }
        .onDisappear {
            // All photos can be pushed above Atlas. Keep the picks while Atlas is still on that stack.
            if !router.showsAtlas { filterTask?.cancel() }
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
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
        .allowsHitTesting(false)
    }

    private var dock: some View {
        VStack(spacing: 8) {
            if showsPeople && !named.isEmpty {
                AtlasPeoplePanel(people: named, pick: peoplePick, pendingPerson: pendingPerson,
                                 toggle: togglePerson, setOnly: setOnly)
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { peopleHeight = $0 }
                    .transition(.opacity)
            }
            HStack(spacing: 10) {
                BackOrb()
                Spacer(minLength: 0)
                if !named.isEmpty {
                    AtlasPeopleButton(people: named, pick: peoplePick, expanded: showsPeople) {
                        Haptics.tick()
                        withAnimation(panelAnimation) { showsPeople.toggle() }
                    }
                }
                Spacer(minLength: 0)
                TimelineOrb(label: "All photos") {
                    guard let newestDay else { return }
                    Haptics.tick()
                    router.openAllPhotos(on: newestDay)
                }
                .disabled(newestDay == nil)
                .opacity(newestDay == nil ? 0.45 : 1)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, 8)
    }

    private func open(_ group: AtlasScene.TappedGroup, fromTap: Bool) {
        guard group.revision == store.pageRevision else { return }
        if fromTap { tapGate = UUID() }
        if let light, light.initialRevision == group.revision, light.initialGroup == group.id { return }
        Haptics.tick()
        selection.done()
        withAnimation(panelAnimation) {
            showsPeople = false
            sheet = nil
            let place = group.place
            light = OpenLight(title: place.city ?? place.country ?? "somewhere", initialGroup: group.id,
                              initialRevision: group.revision, marker: group.marker, source: group)
        }
    }

    private func expand() {
        Haptics.tick()
        withAnimation(panelAnimation) { expanded = true }
    }

    private func closeLight() {
        guard light != nil else { return }
        selection.done()
        withAnimation(panelAnimation) {
            light = nil
            sheet = nil
            expanded = false
        }
    }

    private func closeMapOverlays() {
        closeLight()
        if showsPeople {
            withAnimation(panelAnimation) { showsPeople = false }
        }
    }

    private func loadSheet(for opened: OpenLight, revision: Int) async {
        do {
            var opened = opened
            var latest: Atlas.Sheet?
            if let source = opened.source {
                let first = try await Self.firstSheet(in: source.library, group: source.id,
                                                      level: source.level, anchorID: source.marker.assetID)
                guard !Task.isCancelled, light?.id == opened.id, revision == store.pageRevision else { return }
                guard let first else { closeLight(); return }
                opened.area = first.area
                opened.source = nil
                light = opened
                if source.revision == revision { latest = first.sheet }
            }
            guard let library = store.pageLibrary, let fullLibrary = store.library, let area = opened.area else { return }
            if latest == nil { latest = try await library.sheet(for: area, in: fullLibrary) }
            guard !Task.isCancelled, light?.id == opened.id, revision == store.pageRevision else { return }
            guard let latest else { closeLight(); return }
            if library.group(containing: area.anchorID, at: AtlasCamera.streetScale) != nil {
                opened.marker = AtlasScene.Marker(assetID: area.anchorID, isPhoto: opened.marker.isPhoto)
            } else if library.group(containing: opened.marker.assetID, at: AtlasCamera.streetScale) == nil,
                      let first = latest.assets.first {
                opened.marker = AtlasScene.Marker(assetID: first.id, isPhoto: opened.marker.isPhoto)
            }
            if sheet != nil { selection.done() }
            sheet = latest
            sheetRevision = revision
            light = opened
        } catch {
            // SwiftUI cancels the previous subtree walk when the light or library revision changes.
        }
    }

    @concurrent nonisolated private static func firstSheet(
        in library: Atlas.Library, group: Int, level: Int, anchorID: String
    ) async throws -> (sheet: Atlas.Sheet, area: Atlas.Library.OpenArea)? {
        guard let sheet = try await library.sheet(for: group) else { return nil }
        try Task.checkCancellation()
        return (sheet, Atlas.Library.OpenArea(assetIDs: sheet.assets.map(\.id), anchorID: anchorID, level: level))
    }

    private func togglePerson(_ id: String) {
        Haptics.tick()
        var pick = peoplePick
        if pick.ids.contains(id) {
            pick.ids.removeAll { $0 == id }
            applyFilter(pick, anchor: pick.ids.last)
        } else {
            pick.ids.append(id)
            applyFilter(pick, anchor: id)
        }
    }

    private func setOnly(_ only: Bool) {
        guard peoplePick.only != only else { return }
        var pick = peoplePick
        pick.only = only
        applyFilter(pick, anchor: pendingPerson ?? pick.ids.last)
    }

    private func applyFilter(_ pick: PersonTimeline.Together, anchor: String?) {
        filterTask?.cancel()
        store.cancelFilterChange()
        guard let anchor else {
            peoplePick = .init()
            pendingPerson = nil
            store.clearFilter()
            return
        }

        peoplePick = pick
        pendingPerson = anchor
        filterTask = Task {
            do {
                // The filter only needs who is in each photo, so it never waits for face boxes.
                let entries = try await session.people.knownTimelineAssets(for: anchor)
                try Task.checkCancellation()
                guard router.showsAtlas else { return }
                await store.setFilter(pick, anchoredAt: anchor, entries: entries)?.value
                try Task.checkCancellation()
                pendingPerson = nil
            } catch {
                guard !Task.isCancelled, router.showsAtlas else { return }
                session.actions.show(Toast(message: "Couldn't load photos: \(AssetActions.describe(error))", isError: true))
                var remaining = pick
                remaining.ids.removeAll { $0 == anchor }
                applyFilter(remaining, anchor: remaining.ids.last)
            }
        }
    }

    private struct Scene: UIViewRepresentable {
        let library: Atlas.Library?
        let revision: Int
        let pipeline: ImagePipeline
        let openingPlace: GeoPoint?
        let insets: UIEdgeInsets
        let titleHeight: CGFloat
        let reduceMotion: Bool
        let voiceOver: Bool
        let reset: Int
        let selected: AtlasScene.Marker?
        let sheetHeight: CGFloat
        let panelWidth: CGFloat
        let peopleLift: CGFloat
        let onHeading: (Atlas.Heading?, Int) -> Void
        let onZoomed: (Bool) -> Void
        let onTapGroup: (AtlasScene.TappedGroup, Bool) -> Void
        let onTapEmpty: () -> Void

        func makeUIView(context: Context) -> AtlasScene { AtlasScene(pipeline: pipeline, openingPlace: openingPlace) }

        func updateUIView(_ view: AtlasScene, context: Context) {
            view.onHeading = onHeading
            view.onZoomed = onZoomed
            view.onTapGroup = onTapGroup
            view.onTapEmpty = onTapEmpty
            view.update(library: library, revision: revision, isPad: UIDevice.current.userInterfaceIdiom == .pad,
                        insets: insets, titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver, reset: reset,
                        selected: selected, sheetHeight: sheetHeight, panelWidth: panelWidth, peopleLift: peopleLift)
        }

        static func dismantleUIView(_ view: AtlasScene, coordinator: ()) { view.stop() }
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

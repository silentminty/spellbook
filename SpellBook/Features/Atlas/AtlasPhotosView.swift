import SwiftUI

struct AtlasPhotosView: View {
    let route: AtlasPhotoRoute

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photos: Atlas.AreaPhotos?
    @State private var selection = SelectionModel()

    var body: some View {
        AtlasPhotosGrid(photos: photos, selection: selection, showsBottomBar: true) {
            AtlasPhotosTitle(title: photos?.title ?? route.title, subtitle: photos?.subtitle, close: close)
                .padding(.horizontal, 6)
                .padding(.top, 12)
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(transition)
        .focusedSceneValue(\.selectionModel, selection)
        .accessibilityAction(.escape, close)
        .task(id: session.atlas.pageRevision) { await load(revision: session.atlas.pageRevision) }
    }

    private var transition: AnyNavigationTransition {
        if reduceMotion { return AnyNavigationTransition(.crossFade) }
        if let zoomNamespace { return AnyNavigationTransition(.zoom(sourceID: route.id, in: zoomNamespace)) }
        return AnyNavigationTransition(.automatic)
    }

    private func load(revision: Int) async {
        let store = session.atlas
        do {
            let latest = try await store.photos(
                in: route.area, openedAt: route.revision, omittingCountry: route.omittingCountry)
            guard !Task.isCancelled, store.pageRevision == revision else { return }
            guard let latest else { close(); return }
            if photos != nil { selection.done() }
            photos = latest
        } catch {
            // A new revision or a navigation change cancels the subtree walk.
        }
    }

    private func close() {
        router.closeAtlasPhotos(route, in: stackSection ?? router.section, inSearchStack: inSearchStack)
    }
}

struct AtlasPhotosGrid<Heading: View>: View {
    let photos: Atlas.AreaPhotos?
    let selection: SelectionModel
    let showsBottomBar: Bool
    @ViewBuilder let heading: () -> Heading

    @Environment(Router.self) private var router
    @Environment(\.inSearchStack) private var inSearchStack

    var body: some View {
        let years = photos?.years ?? []
        let rows =
            showsBottomBar
            ? years.map { PhotoSectionJumpRow(id: $0.year, title: String($0.year), assets: $0.assets) } : []
        PhotoSectionGrid(
            sections: years, sectionID: \.year, jumpRows: rows,
            jumpSubtitle: Atlas.photoCount(photos?.assets.count ?? 0), jumpHint: "Shows the years on this page",
            initialSection: nil, selection: selection, openTimeline: openTimeline, showsBottomBar: showsBottomBar
        ) {
            heading()
        } sectionContent: { year, layout in
            VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
                PhotoSectionHeader(
                    title: String(year.year), subtitle: year.subtitle,
                    accessibilityTitle: "\(year.year), \(year.subtitle)", assets: year.assets, selection: selection)
                PhotoSectionMosaic(photos: year.mosaic, layout: layout, selection: selection) { asset in
                    if let photos { router.openViewer(asset, in: photos.assets) }
                }
            }
        }
        .overlay {
            if photos == nil {
                ProgressView().accessibilityLabel("Loading photos here")
            }
        }
    }

    private func openTimeline(_ year: Int) {
        guard let asset = photos?.years.first(where: { $0.year == year })?.assets.first else { return }
        router.openAllPhotos(on: LocalClock.startOfDay(asset.localDate), inSearchStack: inSearchStack)
    }
}

struct AtlasPhotosTitle: View {
    let title: String
    let subtitle: String?
    let close: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState(for: .voiceOver) private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .titleStyle(42, casing: nil)
                .lineLimit(2)
                .minimumScaleFactor(0.65)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityAction(.escape, close)
            if let subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
            if let peopleLine {
                Text(peopleLine).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            guard voiceOver else { return }
            await Task.yield()
            if !Task.isCancelled { titleFocused = true }
        }
    }

    private var peopleLine: String? {
        let filter = session.atlas.appliedFilter
        let names = filter.ids.compactMap { id in session.people.named.first { $0.id == id }?.displayName }
        guard !names.isEmpty else { return nil }
        return (filter.only ? "Only " : "With ") + PeopleNames.joined(names)
    }
}

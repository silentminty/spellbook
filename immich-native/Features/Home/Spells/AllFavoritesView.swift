import SwiftUI

/// Every favorite, one section per year, newest first. Pushed from the By heart page's middle button. It is the shared
/// section grid that Years ago today uses, so it has the same buttons, selection, sharing and deleting.
/// Spec: `docs/spells/by-heart.md`, "All favorites".
struct AllFavoritesView: View {
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: Content?
    @State private var selection = SelectionModel()

    /// What the grid draws, built off the main thread each time the favorites change, never while the page redraws.
    private nonisolated struct Content: Sendable {
        let years: [Year]
        let sections: [ByHeart.YearSection]
        let jumpRows: [PhotoSectionJumpRow]
        let heading: String
        let total: Int

        init(favorites: [Asset]) {
            let sections = ByHeart.sections(favorites)
            self.sections = sections
            years = sections.compactMap { section in
                section.cover.map { Year(section: section, mosaic: PhotoMosaic(cover: $0, assets: section.assets)) }
            }
            jumpRows = sections.map { PhotoSectionJumpRow(id: $0.year, title: String($0.year), assets: $0.assets) }
            heading = ByHeart.headingLine(sections)
            total = favorites.count
        }
    }

    private nonisolated struct Year: Sendable {
        let section: ByHeart.YearSection
        let mosaic: PhotoMosaic
        var year: Int { section.year }
    }

    private var store: ByHeartStore { session.byHeart }

    var body: some View {
        Group {
            if let content {
                PhotoSectionGrid(sections: content.years, sectionID: \.year,
                                 jumpRows: content.jumpRows, jumpSubtitle: ByHeart.countLine(content.total),
                                 jumpHint: "Shows the years on this page",
                                 initialSection: nil,
                                 selection: selection, openTimeline: { openTimeline($0, content: content) }) {
                    heading(content)
                } sectionContent: { year, layout in
                    AllFavoritesYear(year: year.section, mosaic: year.mosaic, layout: layout, selection: selection,
                                     open: { router.openViewer($0, in: store.favorites) })
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottomLeading) {
                        BackOrb().padding(.leading, 12).padding(.bottom, 6)
                    }
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .focusedSceneValue(\.selectionModel, selection)
        .task(id: store.revision) {
            let favorites = store.favorites
            let updated = await Task.detached(priority: .userInitiated) { Content(favorites: favorites) }.value
            guard !Task.isCancelled else { return }
            content = updated
        }
    }

    private func openTimeline(_ year: Int, content: Content) {
        if let day = ByHeart.timelineDay(year: year, in: content.sections) { router.openAllPhotos(on: day) }
    }

    private func heading(_ content: Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("by heart").titleStyle()
                .accessibilityAddTraits(.isHeader)
            Text(content.heading)
                .font(content.total == 0 ? .subheadline : .subheadline.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
    }
}

private struct AllFavoritesYear: View {
    let year: ByHeart.YearSection
    let mosaic: PhotoMosaic
    let layout: PhotoSectionGridLayout
    let selection: SelectionModel
    let open: (Asset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
            PhotoSectionHeader(title: String(year.year), subtitle: year.subtitle,
                               accessibilityTitle: "\(year.year), \(year.subtitle)",
                               assets: year.assets, selection: selection)
            PhotoSectionMosaic(photos: mosaic, layout: layout, selection: selection, open: open)
        }
    }
}

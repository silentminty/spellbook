import SwiftUI

struct YearsAgoTodayView: View {
    let today: Date
    let initialYear: Int?
    /// Photos from `today`'s own year are on the page too.
    var withThisYear = false
    /// Told which year is at the top of the page as it scrolls.
    var onTopYear: ((Int) -> Void)? = nil

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: Content?
    @State private var selection = SelectionModel()
    /// Whether the page has reached the year it opens at.
    @State private var hasLanded = false

    private nonisolated struct Content: Sendable {
        let page: Spells.YearsAgoTodayPage
        let jumpRows: [PhotoSectionJumpRow]
    }

    private struct LibraryRevision: Equatable {
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
    }

    var body: some View {
        let revision = LibraryRevision(
            revision: session.library.revision, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides)
        Group {
            if let content {
                let rows = content.jumpRows
                PhotoSectionGrid(
                    sections: content.page.sections, sectionID: \.year,
                    jumpRows: rows, jumpSubtitle: subtitle(rows),
                    jumpHint: "Shows the years on this page",
                    initialSection: YearsAgoTodayNavigation.initialScrollYear(rows.map(\.id), requested: initialYear),
                    selection: selection, openTimeline: { openTimeline($0, rows: rows) }
                ) {
                    heading(rows)
                } sectionContent: { section, layout in
                    YearsAgoTodayYear(
                        today: today, section: section, layout: layout, selection: selection,
                        open: { router.openViewer($0, in: content.page.assets) }
                    )
                    .onGeometryChange(for: Bool.self) { geometry in
                        // The first year is at the top as long as any of it is left.
                        let frame = geometry.frame(in: .scrollView(axis: .vertical))
                        return (section.year == rows.first?.id || frame.minY <= 120) && frame.maxY > 120
                    } action: { isAtTop in
                        if isAtTop { report(section.year, rows: rows) }
                    }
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
        .task(id: revision) {
            let assets = session.library.assets
            let date = today
            let withThisYear = withThisYear
            let updated = await Task.detached {
                let visible = LibraryOrder.applying(
                    removed: revision.removed, favorites: revision.favorites, to: assets)
                let page = Spells.yearsAgoTodayPage(visible, today: date, withThisYear: withThisYear)
                return Content(page: page, jumpRows: page.sections.map(PhotoSectionJumpRow.init))
            }.value
            guard !Task.isCancelled else { return }
            content = updated
        }
    }

    private func report(_ year: Int, rows: [PhotoSectionJumpRow]) {
        if !hasLanded {
            let landing = YearsAgoTodayNavigation.initialScrollYear(rows.map(\.id), requested: initialYear)
            guard landing == nil || landing == year else { return }
            hasLanded = true
        }
        onTopYear?(year)
    }

    private func subtitle(_ rows: [PhotoSectionJumpRow]) -> String {
        SpellSubtitle.yearsAgo(years: rows.count, photos: rows.reduce(0) { $0 + $1.count })
    }

    private func openTimeline(_ year: Int, rows: [PhotoSectionJumpRow]) {
        if let day = YearsAgoTodayNavigation.timelineDate(today: today, years: rows.map(\.id), visibleYear: year) {
            router.openAllPhotos(on: day)
        }
    }

    private func heading(_ rows: [PhotoSectionJumpRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalClock.string(today, .dayMonthLong)).titleStyle()
                .accessibilityAddTraits(.isHeader)
            Text(rows.isEmpty ? "No photos from this day in earlier years" : subtitle(rows))
                .font(rows.isEmpty ? .subheadline : .subheadline.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
    }
}

private struct YearsAgoTodayYear: View {
    let today: Date
    let section: Spells.YearsAgoTodayPage.Section
    let layout: PhotoSectionGridLayout
    let selection: SelectionModel
    let open: (Asset) -> Void

    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @State private var heroOnScreen = false
    @State private var people: YearsAgoTodayPeopleStore.PeopleByAssetID?

    var body: some View {
        VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
            PhotoSectionHeader(
                title: String(section.year), subtitle: section.subtitle,
                accessibilityTitle:
                    "\(section.year), \(section.subtitle), \(SpellSubtitle.photoCount(section.assets.count))",
                assets: section.assets, selection: selection)
            if let cover = Spells.yearsAgoTodayCover(
                section.assets, peopleByAssetID: app.network.isOnline ? people : nil)
            {
                PhotoSectionMosaic(
                    photos: PhotoMosaic(cover: cover, assets: section.assets), layout: layout,
                    selection: selection, open: open, onCoverVisibilityChange: { heroOnScreen = $0 })
            }
        }
        .task(id: heroOnScreen && app.network.isOnline) {
            guard heroOnScreen, app.network.isOnline else { return }
            let result = await session.yearsAgoTodayPeople.people(today: today, years: [section.year])
            guard !Task.isCancelled else { return }
            people = result
        }
    }
}

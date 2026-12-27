import SwiftUI

struct PersonYearView: View {
    let personID: String
    let year: Int
    let initialMonth: Int?
    /// The People page's With / Only filter.
    var together = PersonTimeline.Together()

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: Content?
    @State private var failed = false
    @State private var retry = 0
    @State private var selection = SelectionModel()
    /// The months on screen.
    @State private var visibleMonths: Set<Int> = []

    private nonisolated struct Content: Sendable {
        let page: PersonYearPage
        let jumpRows: [PhotoSectionJumpRow]
        /// The year's months as the page shows them.
        let months: [PersonTimeline.Month]
        /// How many face positions were known when this was built.
        let faceCount: Int
        /// The months on screen have newer positions, which wait until they no longer are.
        let withheldMonths: Set<Int>
    }

    /// A new value stops asking for the old one's face positions.
    private struct FaceRequest: Equatable, Sendable {
        let load: LoadRequest
        let months: Set<Int>
    }

    private struct LoadRequest: Equatable, Sendable {
        let removedIDs: Set<String>
        let retry: Int
    }

    var body: some View {
        let request = LoadRequest(removedIDs: session.actions.removedIDs, retry: retry)
        Group {
            if let content {
                let page = content.page
                PhotoSectionGrid(
                    sections: page.months, sectionID: \.id, jumpRows: content.jumpRows,
                    jumpSubtitle: summary(page), jumpHint: "Shows the months on this page",
                    initialSection: page.initialSection(month: initialMonth), selection: selection,
                    openTimeline: { openTimeline($0, in: page) }
                ) {
                    heading(page)
                } sectionContent: { month, layout in
                    monthSection(month, layout: layout, page: page)
                        .onScrollVisibilityChange(threshold: 0.001) { isVisible in
                            if isVisible { visibleMonths.insert(month.id) } else { visibleMonths.remove(month.id) }
                        }
                        .onDisappear { visibleMonths.remove(month.id) }
                }
            } else {
                loading
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .focusedSceneValue(\.selectionModel, selection)
        .task(id: request) { await load(removedIDs: request.removedIDs) }
        .task(id: content == nil ? nil : FaceRequest(load: request, months: visibleMonths)) {
            if content != nil { await findFaces(around: visibleMonths, removedIDs: request.removedIDs) }
        }
    }

    private var loading: some View {
        VStack(spacing: 12) {
            if failed {
                Text("Couldn't load photos").font(.headline).foregroundStyle(Tokens.textSecondary)
                Button("Try again") { retry += 1 }.buttonStyle(GlassPillStyle())
            } else {
                ProgressView().accessibilityLabel("Loading photos")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            BackOrb().padding(.leading, 12).padding(.bottom, 6)
        }
    }

    private func heading(_ page: PersonYearPage) -> some View {
        let name = session.people.person(personID)?.displayName ?? "Unnamed"
        let others = together.ids.map { session.people.person($0)?.displayName ?? "Unnamed" }
        let who = PeopleNames.with(name, others, only: together.only)
        return HStack(spacing: 12) {
            PersonAvatar(personId: personID, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: -10) {
                        ForEach(together.ids.prefix(3), id: \.self) { id in
                            PersonAvatar(personId: id, size: 28)
                                .overlay { Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5) }
                        }
                    }
                    .offset(x: 8, y: 6)
                }
                .padding(.trailing, together.isEmpty ? 0 : 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(who) in \(String(page.year))").titleStyle()
                    .accessibilityAddTraits(.isHeader)
                Text(page.months.isEmpty ? "No photos from this year" : summary(page))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
    }

    private func summary(_ page: PersonYearPage) -> String {
        let months = page.months.count
        let yearsAgo = Calendar(identifier: .gregorian).component(.year, from: .now) - page.year
        let relativeYear =
            switch yearsAgo {
            case ..<0: "In \((-yearsAgo).formatted()) \(yearsAgo == -1 ? "year" : "years")"
            case 0: "This year"
            default: Spells.yearsAgoTodaySubtitle(yearsAgo)
            }
        return
            "\(SpellSubtitle.photoCount(page.assets.count)) · \(months) \(months == 1 ? "month" : "months") · \(relativeYear)"
    }

    private func monthSection(
        _ month: PersonYearPage.Month, layout: PhotoSectionGridLayout,
        page: PersonYearPage
    ) -> some View {
        let title = month.title
        let count = SpellSubtitle.photoCount(month.assets.count)
        return VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
            PhotoSectionHeader(
                title: title, subtitle: count, accessibilityTitle: "\(title), \(count)",
                assets: month.assets, selection: selection)
            PhotoSectionMosaic(
                photos: month.photos, layout: layout, selection: selection,
                open: { router.openViewer($0, in: page.assets) })
        }
    }

    private func openTimeline(_ section: Int, in page: PersonYearPage) {
        if let month = page.months.first(where: { $0.id == section }) {
            router.openAllPhotos(inMonth: month.date, inSearchStack: inSearchStack)
        }
    }

    private func load(removedIDs: Set<String>) async {
        failed = false
        do {
            try await show(removedIDs: removedIDs)
        } catch {
            if !Task.isCancelled && content == nil { failed = true }
        }
    }

    /// Face positions choose each month's cover. They are asked for the months on screen and next to them.
    private func findFaces(around months: Set<Int>, removedIDs: Set<String>) async {
        do {
            // Passing a month isn't looking at it.
            try await Task.sleep(for: .milliseconds(300))
            try await showNewFaces(months, removedIDs: removedIDs)
            for photos in FaceWindow.batches(content?.months ?? [], around: months) {
                await session.people.lookUpFaces(of: personID, in: photos)
                try Task.checkCancellation()
                try await showNewFaces(months, removedIDs: removedIDs)
            }
        } catch {
            // Canceled, or the photos couldn't be loaded: the page stays as it is.
        }
    }

    private func showNewFaces(_ months: Set<Int>, removedIDs: Set<String>) async throws {
        guard let content else { return }
        let hasNew = session.people.faceCount(for: personID) != content.faceCount
        if hasNew || !content.withheldMonths.isSubset(of: months) { try await show(removedIDs: removedIDs) }
    }

    /// Builds the page from the photos and face positions known now. The months on screen keep their covers.
    private func show(removedIDs: Set<String>) async throws {
        let year = year
        let together = together
        while true {
            try Task.checkCancellation()
            let visible = visibleMonths
            let shown = (content?.months ?? []).filter { visible.contains($0.id) }.flatMap(\.assets)
            let known = try await session.people.timelineAssets(for: personID, keeping: shown)
            let updated = await Task.detached(priority: .userInitiated) {
                let entries = known.entries.filter { !removedIDs.contains($0.id) }
                let timeline = PersonTimeline(assets: entries).together(together)
                let page = PersonYearPage(year: year, timeline: timeline)
                let rows = page.months.map { PhotoSectionJumpRow(id: $0.id, title: $0.title, assets: $0.assets) }
                return Content(
                    page: page, jumpRows: rows, months: timeline.years.first { $0.id == year }?.months ?? [],
                    faceCount: known.faceCount, withheldMonths: known.withheld ? visible : [])
            }.value
            try Task.checkCancellation()
            guard visibleMonths == visible else { continue }
            session.remember(updated.page.assets)
            content = updated
            return
        }
    }
}

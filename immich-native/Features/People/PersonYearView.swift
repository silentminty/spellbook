import SwiftUI

struct PersonYearView: View {
    let personID: String
    let year: Int
    let initialMonth: Int?
    /// The People page's With / Only filter.
    var together = PersonTimeline.Together()

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: Content?
    @State private var failed = false
    @State private var retry = 0
    @State private var selection = SelectionModel()

    private nonisolated struct Content: Sendable {
        let page: PersonYearPage
        let jumpRows: [PhotoSectionJumpRow]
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
                PhotoSectionGrid(sections: page.months, sectionID: \.id, jumpRows: content.jumpRows,
                                 jumpSubtitle: summary(page), jumpHint: "Shows the months on this page",
                                 initialSection: page.initialSection(month: initialMonth), selection: selection,
                                 openTimeline: { openTimeline($0, in: page) }) {
                    heading(page)
                } sectionContent: { month, layout in
                    monthSection(month, layout: layout, page: page)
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
        let relativeYear = switch yearsAgo {
        case ..<0: "In \((-yearsAgo).formatted()) \(yearsAgo == -1 ? "year" : "years")"
        case 0: "This year"
        default: Spells.yearsAgoTodaySubtitle(yearsAgo)
        }
        return "\(SpellSubtitle.photoCount(page.assets.count)) · \(months) \(months == 1 ? "month" : "months") · \(relativeYear)"
    }

    private func monthSection(_ month: PersonYearPage.Month, layout: PhotoSectionGridLayout,
                              page: PersonYearPage) -> some View {
        let title = month.title
        let count = SpellSubtitle.photoCount(month.assets.count)
        return VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
            PhotoSectionHeader(title: title, subtitle: count, accessibilityTitle: "\(title), \(count)",
                               assets: month.assets, selection: selection)
            PhotoSectionMosaic(photos: month.photos, layout: layout, selection: selection,
                               open: { router.openViewer($0, in: page.assets) })
        }
    }

    private func openTimeline(_ section: Int, in page: PersonYearPage) {
        if let month = page.months.first(where: { $0.id == section }) {
            router.openAllPhotos(inMonth: month.date)
        }
    }

    private func load(removedIDs: Set<String>) async {
        failed = false
        do {
            let known = try await session.people.knownTimelineAssets(for: personID)
            try Task.checkCancellation()
            try await apply(known, removedIDs: removedIDs)

            // Publish the grid before waiting for the face boxes that can improve its covers.
            let refined = try await session.people.timelineAssets(for: personID)
            try Task.checkCancellation()
            if known.count != refined.count || zip(known, refined).contains(where: { $0.faceBox != $1.faceBox }) {
                try await apply(refined, removedIDs: removedIDs)
            }
        } catch {
            if !Task.isCancelled && content == nil { failed = true }
        }
    }

    private func apply(_ entries: [PersonAsset], removedIDs: Set<String>) async throws {
        let year = year
        let together = together
        let updated = await Task.detached(priority: .userInitiated) {
            let timeline = PersonTimeline(assets: entries.filter { !removedIDs.contains($0.id) }).together(together)
            let page = PersonYearPage(year: year, timeline: timeline)
            let rows = page.months.map { PhotoSectionJumpRow(id: $0.id, title: $0.title, assets: $0.assets) }
            return Content(page: page, jumpRows: rows)
        }.value
        try Task.checkCancellation()
        session.remember(updated.page.assets)
        content = updated
    }
}

import SwiftUI
import UIKit

/// Years ago today: you stand in a corridor of years with one photo for each, the older ones farther away.
/// A tap on the photo in front opens the Viewer over all of the day's photos. Spec: `docs/spells/years-ago-today.md`.
struct YearsCorridorView: View {
    let today: Date
    let initialYear: Int?
    /// Photos from `today`'s own year are on the page too.
    var withThisYear = false
    /// The photo the page was opened from, which stands for its year.
    var photoID: String?

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.zoomNamespace) private var zoomNamespace
    @State private var content: Content?
    @State private var walker = YearsCorridorWalker()
    /// The photo that stands for each year.
    @State private var covers: [Int: Asset] = [:]
    /// Those covers with the words on them, made when a cover changes and not on every step.
    @State private var photos: [YearsCorridorPhoto] = []
    @State private var people: YearsAgoTodayPeopleStore.PeopleByAssetID = [:]
    /// The photos show once the people for the first covers are known, or after a moment without an answer.
    @State private var isReady = false
    @State private var share = ShareFlow()
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var headerHeight = 70.0
    /// Set when the page was opened from the Home tile, which then follows the year here and takes the photo back.
    @State private var opening: YearsCorridorOpening?
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private nonisolated struct Content: Sendable {
        let page: Spells.YearsAgoTodayPage
        let corridor: YearsCorridor
        /// Built from the whole library, so a day without photos really has none.
        let isComplete: Bool
    }

    /// What the Viewer grows out of and shrinks back into, whichever photo it shows by then.
    private static let zoomID = "years-corridor-front"

    private struct LibraryRevision: Equatable {
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
        let isComplete: Bool
    }

    private struct PeopleLookup: Equatable {
        let years: [Int]
        let isOnline: Bool
    }

    private var section: AppSection { stackSection ?? router.section }

    private var isOnTop: Bool {
        if router.section == section, case .yearsAgoToday? = router.paths[section]?.last { true } else { false }
    }

    private var peopleLookup: PeopleLookup {
        PeopleLookup(
            years: content?.corridor.peopleYears(front: walker.settled) ?? [], isOnline: app.network.isOnline)
    }

    var body: some View {
        let revision = LibraryRevision(
            revision: session.library.revision, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides,
            isComplete: session.library.state == .ready)
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            let window = CGSize(
                width: safe.size.width + insets.leading + insets.trailing,
                height: safe.size.height + insets.top + insets.bottom)
            let room = YearsCorridor.Room(window: window, isPad: isPad)
            page(insets: insets, room: room, landscape: safe.size.width > safe.size.height)
                .background { background(room) }
        }
        .background { keys }
        .foregroundStyle(.white)
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .shareFlow(share)
        .debugFlight { openAllPhotos() }
        .onAppear(perform: takeOpening)
        .task(id: revision) { await load(revision) }
        .task(id: peopleLookup) { await loadPeople(peopleLookup) }
        .task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            isReady = true
        }
        .onChange(of: walker.settled) { refreshCovers() }
        .onChange(of: front?.id) { showOnTile() }
    }

    // MARK: Layout

    private func page(insets: EdgeInsets, room: YearsCorridor.Room, landscape: Bool) -> some View {
        let barBottom = room == .narrow ? 6.0 : 12
        return ZStack {
            if let content, isReady, !photos.isEmpty {
                GeometryReader { screen in
                    let stage = YearsCorridor.Stage(
                        size: screen.size, top: insets.top + headerHeight,
                        bottom: screen.size.height - insets.bottom - barBottom - DialStyle.height, room: room,
                        safeTop: insets.top)
                    ZStack(alignment: .topLeading) {
                        flightPlace(stage)
                        zoomPlace(stage)
                        YearsCorridorScene(
                            corridor: content.corridor, stage: stage, walker: walker, photos: photos, open: openFront,
                            isFrontAway: router.yearsAgoPhotoIsAway)
                        spokenElement(stage, content: content, photos: photos)
                    }
                }
                .ignoresSafeArea()
            } else if content?.page.sections.isEmpty == true, content?.isComplete == true {
                Text("No photos from this day in earlier years")
                    .font(.headline).multilineTextAlignment(.center).padding(.horizontal, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().tint(.white).controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            header(room: room, landscape: landscape)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    headerHeight = $0
                }
        }
        .overlay(alignment: .bottom) { bottomBar(room).padding(.bottom, barBottom) }
        // The photo from the Home tile may land now.
        .onChange(of: landingPhoto(among: photos), initial: true) { _, front in
            if let front { router.yearsAgoFlight?.arrive(front, at: flightAnchor) }
        }
    }

    /// The front photo, once the corridor shows its photos.
    private func landingPhoto(among photos: [YearsCorridorPhoto]) -> YearsCorridorPhoto? {
        guard isReady else { return nil }
        return photos.first { $0.index == walker.rest }
    }

    private func background(_ room: YearsCorridor.Room) -> some View {
        // The light comes from where the corridor leads.
        let glow =
            switch room {
            case .narrow: UnitPoint(x: 0.5, y: 0.16)
            case .tall: UnitPoint(x: 0.55, y: 0.2)
            case .wide: UnitPoint(x: 0.68, y: 0.34)
            }
        return GeometryReader { screen in
            RadialGradient(
                stops: [
                    .init(color: Color(hex: 0x2A2C52), location: 0),
                    .init(color: Color(hex: 0x0D0F1E), location: 0.46),
                    .init(color: Color(hex: 0x05060C), location: 1),
                ], center: glow, startRadius: 0,
                endRadius: hypot(screen.size.width * max(glow.x, 1 - glow.x), screen.size.height * (1 - glow.y)))
        }
        .ignoresSafeArea()
    }

    private func header(room: YearsCorridor.Room, landscape: Bool) -> some View {
        let landscape = landscape && room == .narrow
        let dateSize = room == .narrow ? titleSize * (landscape ? 0.65 : 1) : titleSize * 60 / 46
        let sections = content?.page.sections ?? []
        // Sideways there is little height, so the count goes beside a smaller date.
        let layout =
            landscape
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return HStack(alignment: .top) {
            layout {
                if !sections.isEmpty {
                    Text(
                        SpellSubtitle.yearsAgo(
                            years: sections.count, photos: sections.reduce(0) { $0 + $1.assets.count })
                    )
                    .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(1.2).lineLimit(1)
                    .layoutPriority(-1)
                }
                Text(LocalClock.string(today, .dayMonthLong))
                    .font(.system(size: dateSize, weight: .ultraLight))
                    .textCase(.lowercase).tracking(-1).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                    .layoutPriority(1)
            }
            .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
            .allowsHitTesting(false)
            Spacer(minLength: 8)
            if let front = front { shareButton(front) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, room == .narrow ? 20 : 32).padding(.trailing, room == .narrow ? 14 : 32)
        .padding(.top, room == .narrow ? 7 : 16)
    }

    private func shareButton(_ asset: Asset) -> some View {
        Button {
            Haptics.tap()
            share.share([asset.id], client: session.client)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share")
    }

    private func bottomBar(_ room: YearsCorridor.Room) -> some View {
        let years = content?.corridor.years ?? []
        let yearWidth: CGFloat = room == .narrow ? 50 : 70
        return HStack(spacing: 10) {
            BackOrb(action: backToTile, swipeActs: true)
                .keyboardShortcut(.cancelAction)
            if years.count > 1, let content {
                YearBar(
                    years: years, current: years[content.corridor.clamped(walker.rest)], yearWidth: yearWidth
                ) { year in
                    walker.walk(
                        in: content.corridor, to: content.corridor.index(nearest: year), reduceMotion: reduceMotion)
                }
                // Larger than this, its years run into each other.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                // In a wide window the bar is as long as its years, in the middle.
                .frame(maxWidth: room == .narrow ? .infinity : CGFloat(years.count) * yearWidth + 12)
                .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            if front != nil {
                TimelineOrb { openAllPhotos() }
            }
        }
        .padding(.horizontal, room == .narrow ? 12 : 32)
    }

    /// A keyboard walks the years as they lie on the year bar, and Return opens the photo. Escape is the back button's.
    private var keys: some View {
        Group {
            Button("Older year") { step(1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Newer year") { step(-1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Open photo") { openFront() }.keyboardShortcut(.return, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func step(_ years: Int) {
        guard isOnTop, router.viewer == nil, router.yearsAgoFlight == nil, front != nil,
            let corridor = content?.corridor
        else { return }
        walker.walk(in: corridor, to: walker.rest + years, reduceMotion: reduceMotion)
    }

    /// Where the front photo is, for its flight into All photos.
    private func flightPlace(_ stage: YearsCorridor.Stage) -> some View {
        PhotoFlightAnchorView(anchor: flightAnchor)
            .frame(width: stage.front.width, height: stage.front.height)
            .offset(x: stage.front.minX, y: stage.front.minY)
            .accessibilityHidden(true)
    }

    /// Where the front photo is, for the Viewer.
    private func zoomPlace(_ stage: YearsCorridor.Stage) -> some View {
        let place = Color.clear.frame(width: stage.front.width, height: stage.front.height)
        return Group {
            if let zoomNamespace {
                place.matchedTransitionSource(id: Self.zoomID, in: zoomNamespace) { source in
                    source.clipShape(RoundedRectangle(cornerRadius: 22 * stage.unit, style: .continuous))
                }
            } else {
                place
            }
        }
        .offset(x: stage.front.minX, y: stage.front.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// VoiceOver hears the corridor as one adjustable element, where the front photo is.
    private func spokenElement(
        _ stage: YearsCorridor.Stage, content: Content, photos: [YearsCorridorPhoto]
    ) -> some View {
        let corridor = content.corridor
        let index = corridor.clamped(walker.rest)
        let photo = photos[min(index, photos.count - 1)]
        let count = content.page.sections[index].assets.count
        let words = [String(photo.year), photo.ago, place(photo.asset), SpellSubtitle.photoCount(count)]
        return Color.clear
            .frame(width: stage.front.width, height: stage.front.height)
            .offset(x: stage.front.minX, y: stage.front.minY)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityValue(words.compactMap(\.self).joined(separator: ", "))
            .accessibilityHint("Swipe up for older years, down for newer. Double-tap to open the photo")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 1 : -1
                walker.walk(in: corridor, to: index + step, reduceMotion: reduceMotion)
            }
            .accessibilityAction { openFront() }
    }

    // MARK: Photos

    private var front: Asset? {
        guard isReady, let corridor = content?.corridor, !corridor.years.isEmpty else { return nil }
        return covers[corridor.years[corridor.clamped(walker.rest)]]
    }

    private func hang(_ covers: [Int: Asset], in content: Content) -> [YearsCorridorPhoto] {
        content.page.sections.enumerated().compactMap { index, section in
            guard let asset = covers[section.year] else { return nil }
            let time = "\(LocalClock.string(asset.localDate, .weekdayLong)), "
            let detail = [time + LocalClock.string(asset.localDate, .hourMinute), place(asset)]
            return YearsCorridorPhoto(
                index: index, year: section.year, asset: asset, ago: section.subtitle,
                detail: detail.compactMap(\.self).joined(separator: " · "))
        }
    }

    private func place(_ asset: Asset) -> String? { asset.city ?? asset.country }

    private func load(_ revision: LibraryRevision) async {
        let updated = await Self.build(
            session.library.assets, revision: revision, today: today, withThisYear: withThisYear)
        guard !Task.isCancelled else { return }
        // Stay at the same year when photos come or go.
        let year =
            content.flatMap { old in
                old.corridor.years.isEmpty ? nil : old.corridor.years[old.corridor.clamped(walker.rest)]
            } ?? initialYear
        let changed = content?.corridor != updated.corridor
        content = updated
        if changed { walker.stand(in: updated.corridor, at: updated.corridor.index(nearest: year)) }
        refreshCovers()
    }

    @concurrent private nonisolated static func build(
        _ assets: [Asset], revision: LibraryRevision, today: Date, withThisYear: Bool
    ) async -> Content {
        let visible = LibraryOrder.applying(removed: revision.removed, favorites: revision.favorites, to: assets)
        let page = Spells.yearsAgoTodayPage(visible, today: today, withThisYear: withThisYear)
        return Content(
            page: page, corridor: YearsCorridor(years: page.sections.map(\.year)), isComplete: revision.isComplete)
    }

    private func loadPeople(_ lookup: PeopleLookup) async {
        guard !lookup.years.isEmpty else { return }
        if lookup.isOnline {
            let found = await session.yearsAgoTodayPeople.people(today: today, years: lookup.years)
            guard !Task.isCancelled else { return }
            people.merge(found) { _, new in new }
            refreshCovers()
        }
        isReady = true
    }

    /// Picks each year's cover. The photo in front of you is never swapped while you look at it: a better one that
    /// arrives late waits until you have moved on.
    private func refreshCovers() {
        guard let content else { return }
        let known = app.network.isOnline ? people : nil
        var updated: [Int: Asset] = [:]
        for (index, section) in content.page.sections.enumerated() {
            let shown = covers[section.year]?.id
            let isLookedAt = index == walker.rest && (isReady || opening != nil)
            updated[section.year] = YearsCorridor.cover(
                of: section.assets, photo: photoID, shown: isLookedAt ? shown : nil,
                tile: shown == nil && section.year == opening?.year ? opening?.assetID : nil, people: known)
        }
        if updated != covers { covers = updated }
        let hung = hang(updated, in: content)
        if hung != photos { photos = hung }
    }

    // MARK: The Home tile

    private func takeOpening() {
        guard let taken = router.yearsCorridorOpening else { return }
        router.yearsCorridorOpening = nil
        opening = taken
        if let known = taken.people {
            people = known
            isReady = true
        }
    }

    /// Kept up to date while you walk, so the tile is right however you leave, also with the system's swipe.
    private func showOnTile() {
        guard opening != nil, let front, let corridor = content?.corridor else { return }
        router.yearsAgoTile?.show(
            year: corridor.years[corridor.clamped(walker.rest)], assetID: front.id,
            dayKey: LocalClock.dayKey(today))
    }

    /// Nil leaves as any page does.
    private var backToTile: (() -> Void)? {
        guard opening != nil else { return nil }
        return { leave() }
    }

    /// Back to Home, the front photo into its tile.
    private func leave() {
        let photo = photos.first { $0.index == walker.rest }
        if !reduceMotion, isReady, let photo {
            showOnTile()
            if YearsAgoFlight.close(
                photo, from: flightAnchor, dayKey: LocalClock.dayKey(today), router: router, section: section,
                pipeline: session.pipeline)
            {
                return
            }
        }
        // Leaving already.
        guard router.yearsAgoFlight == nil else { return }
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.pop(in: section) }
    }

    // MARK: Actions

    /// The front photo in the Viewer, which goes on through all of the day's photos, older years to the left as in the
    /// corridor. The corridor follows its year underneath.
    private func openFront() {
        // Not while the page is coming or going, and not twice.
        guard isOnTop, router.viewer == nil, router.yearsAgoFlight == nil, let front,
            let assets = content?.page.assetsOldestFirst
        else { return }
        Haptics.tap()
        router.openViewer(front, in: assets, zoomID: Self.zoomID) { stand(at: LocalClock.year($0.localDate)) }
    }

    /// Out of sight, under the Viewer.
    private func stand(at year: Int) {
        guard let corridor = content?.corridor, !corridor.years.isEmpty else { return }
        let index = corridor.index(nearest: year)
        if index != walker.rest { walker.stand(in: corridor, at: index) }
    }

    /// The front photo lifts off and flies to its place, on that day.
    private func openAllPhotos() {
        guard let asset = front,
            let image = session.pipeline.cached(asset.id, .preview) ?? session.pipeline.cached(asset.id, .thumbnail),
            let anchor = flightAnchor.view
        else {
            if let asset = front {
                withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(at: asset) }
            }
            return
        }
        Haptics.tick()
        flightAnchor.pose = PhotoFlightPose(
            assetID: asset.id, image: image, frame: SpinProjector.fillRect(image: image.size, in: anchor.bounds))
        router.flyToAllPhotos(
            asset, from: flightAnchor, cornerRadius: anchor.bounds.width * 22 / 300,
            leaving: .color(Color(hex: 0x0D0F1E)), timeline: session.timeline, reduceMotion: reduceMotion)
    }
}

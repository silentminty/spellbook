import SwiftUI

/// The People section and the page pushed by the People over time spell.
struct PeopleView: View {
    var initialPerson: String? = nil
    var pushed = false

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    @State private var recentIDs: [String] = []
    @State private var showingAll = false
    @State private var showingWith = false
    /// Who else has to be in the photos, and whether nobody else may be.
    @State private var together = PersonTimeline.Together()
    /// The ruler shows the current year's months instead of the years.
    @State private var rulerMonths = false
    /// Where a drag or tap placed the open year's months on the ruler, kept while that year stays open.
    @State private var rulerAnchor: (year: Int, x: CGFloat)?
    @State private var content: Content?
    @State private var failedRequest: LoadRequest?
    @State private var retry = 0
    @State private var pickIndex = 0
    /// A month (yyyymm) the ruler moved to that has no picks (only videos): its newest item shows instead.
    @State private var heldMonth: Int?
    @State private var playing = false
    @State private var fadeDuration = 0.3
    @State private var share = ShareFlow()
    @State private var flightAnchor = PhotoFlightAnchor()
    /// The photo from the Home tile hasn't landed yet.
    @State private var isArriving = false
    @State private var showsWall = false
    @State private var wallHang: WallHang?

    private struct LoadRequest: Equatable, Sendable {
        let personID: String
        let removedIDs: Set<String>
        let retry: Int
    }

    /// What decides which face positions are wanted. A new value stops asking for the old ones.
    private struct FaceRequest: Equatable, Sendable {
        let load: LoadRequest
        let together: PersonTimeline.Together
        let month: Int
        let playing: Bool
    }

    private nonisolated struct Content: Sendable {
        let id = UUID()
        let request: LoadRequest
        /// How many face positions were known when this was built.
        let faceCount: Int
        /// The month that was on screen has newer positions, which wait until it no longer is.
        let withheldMonth: Int?
        /// Every photo of the person; the row of people they are most often with comes from this.
        let all: PersonTimeline
        let together: PersonTimeline.Together
        /// What the page shows: `all`, limited by `together`.
        let timeline: PersonTimeline
        let viewerAssets: [Asset]

        init(
            request: LoadRequest, faceCount: Int, withheldMonth: Int?, all: PersonTimeline,
            together: PersonTimeline.Together
        ) {
            self.request = request
            self.faceCount = faceCount
            self.withheldMonth = withheldMonth
            self.all = all
            self.together = together
            timeline = all.together(together)
            viewerAssets = timeline.assets.map(\.asset)
        }
    }

    fileprivate struct WallRequest: Hashable {
        let contentID: UUID
        let height: Int
    }

    @Observable fileprivate final class WallHang {
        let request: WallRequest
        let gallery: PeopleWallGallery
        let initialAssetID: String
        let state = GalleryWallState()
        var zoom: CGFloat

        init(request: WallRequest, gallery: PeopleWallGallery, index: Int, zoom: CGFloat) {
            self.request = request
            self.gallery = gallery
            initialAssetID = gallery.photos[index].id
            self.zoom = min(zoom, gallery.maxZoom)
            state.centerX = gallery.layout.frames[index].rect.midX
        }

        var frontPhoto: PersonAsset? { gallery.frontPhoto(at: state.centerX) }
    }

    var body: some View {
        let named = session.people.named
        let focus = pushed ? (selection ?? initialPerson) : (router.peopleFocus ?? selection)
        let person = named.first { $0.id == focus } ?? named.first
        let request = person.map { LoadRequest(personID: $0.id, removedIDs: session.actions.removedIDs, retry: retry) }
        let current = content?.request == request ? content : nil
        let timeline = current?.timeline
        let otherNames = together.ids.map { id in named.first { $0.id == id }?.displayName ?? "Unnamed" }
        let who = person.map { PeopleNames.with($0.displayName, otherNames, only: together.only) }
        GeometryReader { geo in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let dialSpace = !isPad && !pushed ? DialStyle.height + 6 : 0
            ZStack {
                // While this person reloads (after a delete, say) the wall stays up, so it keeps its place.
                let hung = current ?? (content?.request.personID == person?.id ? content : nil)
                if showsWall, let person, current != nil || failedRequest != request,
                    hung == nil || hung?.timeline.wallSubtitle != nil
                {
                    wallPage(
                        person: person, title: who ?? person.displayName, hung: hung, isCurrent: current != nil,
                        named: named, dialSpace: dialSpace
                    )
                    .transition(.opacity)
                } else {
                    portraitPage(
                        person: person, title: who, request: request, current: current,
                        named: named, otherNames: otherNames, geometry: geo, dialSpace: dialSpace
                    )
                    .transition(.opacity)
                }
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .sheet(isPresented: $showingAll) {
            PeopleDirectory(people: named, selectedID: person?.id, select: select)
        }
        .sheet(isPresented: $showingWith) {
            if let person, let current {
                withSheet(person: person, all: current.all, named: named, otherNames: otherNames)
            }
        }
        .shareFlow(share)
        .debugFlight { openAllPhotos(currentPhoto(in: content?.timeline)) }
        .alert(
            "Couldn't share", isPresented: Binding(get: { share.error != nil }, set: { if !$0 { share.error = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(share.error ?? "")
        }
        .task {
            acceptFocus()
            await session.people.ensureLoaded()
        }
        .task(id: request) {
            guard let request else { return }
            await load(request)
        }
        .task(id: together) { await applyTogether() }
        .task(id: faceRequest(current)) { await findFaces(faceRequest(current)) }
        .task(id: playing) {
            guard playing, let timeline else { return }
            await play(timeline)
        }
        .task(id: showsWall ? nil : currentPick(in: timeline)?.id) {
            guard !showsWall, let timeline, heldMonth == nil else { return }
            let neighbors = [timeline.picks[safe: pickIndex + 1]?.id, timeline.picks[safe: pickIndex - 1]?.id]
            session.pipeline.prefetch(neighbors.compactMap { $0 }, .preview)
        }
        .onChange(of: router.peopleFocus) { acceptFocus() }
        .onChange(of: isActivePage ? person?.id : nil, initial: true) { previous, id in
            playing = false
            if previous != id {
                // Another face rehangs the wall; leaving the page goes back to the portrait.
                if previous == nil || id == nil { showsWall = false }
                wallHang = nil
                showingWith = false
            }
            guard let id else { return }
            session.people.recents.recordOpen(id)
            recentIDs = session.people.recents.ids
        }
        .onDisappear { playing = false }
        .onAppear {
            guard pushed, router.tileFlight != nil else { return }
            isArriving = true
            router.tileFlight?.arrive(at: flightAnchor)
        }
        .onChange(of: router.tilePhotoAway) { if router.tilePhotoAway == nil { isArriving = false } }
    }

    private func portraitPage(
        person: PersonInfo?, title: String?, request: LoadRequest?, current: Content?,
        named: [PersonInfo], otherNames: [String], geometry: GeometryProxy, dialSpace: CGFloat
    ) -> some View {
        let timeline = current?.timeline
        // The photo and ruler fill the first screen down to the bottom bar. The constellation is below them, and what
        // scrolls behind the bar fades out.
        let available = geometry.size.height + geometry.safeAreaInsets.top - dialSpace
        let rulerHeight = DialStyle.height + 10
        let bottomBarHeight = DialStyle.height + 12
        let photoHeight = max(260, available - bottomBarHeight - rulerHeight - 6)
        let layout = PeoplePortraitLayout.layout(
            isPad: UIDevice.current.userInterfaceIdiom == .pad,
            size: CGSize(width: geometry.size.width, height: photoHeight))
        let shown = person.flatMap { pictured($0, request: request) } ?? currentPhoto(in: timeline)

        return ScrollView {
            VStack(spacing: 10) {
                portrait(
                    person: person, title: title, request: request, timeline: timeline, layout: layout,
                    top: geometry.safeAreaInsets.top
                )
                .frame(height: photoHeight)
                .overlay(alignment: .top) {
                    portraitHeader(named: named, current: person?.id, photo: currentPhoto(in: timeline), layout: layout)
                        .padding(.top, geometry.safeAreaInsets.top + 6)
                }
                if let person, let timeline, !timeline.picks.isEmpty {
                    yearRuler(person: person, timeline: timeline)
                }
                if let person, let current, !current.all.partners.isEmpty {
                    companions(person: person, all: current.all, named: named, otherNames: otherNames)
                }
            }
            .padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(.container, edges: .top)
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                Color.clear.frame(height: bottomBarHeight - 16 + dialSpace + geometry.safeAreaInsets.bottom)
            }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar(person: person, who: title, timeline: timeline)
                .padding(.bottom, dialSpace)
        }
        .background {
            if layout != .fill, let shown {
                PeopleBackdrop(photo: shown, fade: reduceMotion ? nil : .easeInOut(duration: fadeDuration))
            }
        }
    }

    /// The faces and Share: two lines on iPhone, one where there is room beside the faces.
    @ViewBuilder private func portraitHeader(
        named: [PersonInfo], current: String?, photo: PersonAsset?, layout: PeoplePortraitLayout
    ) -> some View {
        if layout == .fill {
            VStack(alignment: .trailing, spacing: 8) {
                if !named.isEmpty { recents(named, current: current) }
                if let photo { shareButton(photo) }
            }
        } else {
            ZStack(alignment: .trailing) {
                if !named.isEmpty {
                    if layout == .beside {
                        recents(named, current: current)
                            .frame(width: PeoplePortraitLayout.columnWidth - 24)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 12)
                    } else {
                        recents(named, current: current)
                    }
                }
                if let photo { shareButton(photo) }
            }
        }
    }

    /// `hung` is nil while the person's photos load, and not `isCurrent` while they reload.
    private func wallPage(
        person: PersonInfo, title: String, hung: Content?, isCurrent: Bool,
        named: [PersonInfo], dialSpace: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            recents(named, current: person.id)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).titleStyle(48)
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .accessibilityAddTraits(.isHeader)
                Text(hung?.timeline.wallSubtitle ?? " ")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                HStack(spacing: 8) {
                    viewSwitch(wall: true, timeline: hung?.timeline)
                    if let hung, !hung.all.partners.isEmpty {
                        withPill(named: named).layoutPriority(-1)
                        withOnlySwitch()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Rectangle().fill(LivePortraitGalleryStyle.gilt).frame(height: 4)
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let request = hung.map { WallRequest(contentID: $0.id, height: Int(geometry.size.height.rounded())) }
                ZStack {
                    if let hang = wallHang {
                        wallFrames(hang, viewport: geometry.size, current: isCurrent ? hung : nil)
                            .id(hang.request)
                            .background {
                                if isActivePage, let hung, hung.id == hang.request.contentID {
                                    PeopleWallFaces(personID: person.id, timeline: hung.timeline, hang: hang)
                                }
                            }
                            .transition(.opacity)
                    } else {
                        ProgressView().accessibilityLabel("Hanging portraits")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: request) {
                    if let request, let hung { await buildWall(request, timeline: hung.timeline) }
                }
            }

            wallBottomBar(contentID: hung?.id)
                .padding(.bottom, dialSpace)
        }
        .background {
            RadialGradient(
                colors: [Color(hex: 0x523523), Color(hex: 0x2B1C15), Color(hex: 0x150D0A)],
                center: .top, startRadius: 20, endRadius: 690
            )
            .ignoresSafeArea()
        }
    }

    private func wallFrames(_ hang: WallHang, viewport: CGSize, current: Content?) -> some View {
        @Bindable var hang = hang
        let gallery = hang.gallery
        let ready = hang.request.contentID == current?.id
        return LivePortraitGalleryWall(
            layout: gallery.layout, maxZoom: gallery.maxZoom, zoom: $hang.zoom,
            state: hang.state, viewport: viewport, initialAssetID: hang.initialAssetID,
            playback: nil,
            frameContent: { index in
                let asset = gallery.photos[index].asset
                return .init(
                    asset: asset, label: LivePortraits.label(for: asset),
                    accessibilityLabel: LivePortraits.fullLabel(for: asset).replacingOccurrences(of: " · ", with: ", "))
            },
            onTap: { index, _ in
                guard ready, let current else { return }
                router.openViewer(gallery.photos[index].asset, in: current.viewerAssets)
            }
        ) { _ in
            Color.clear
        }
        .allowsHitTesting(ready)
        .accessibilityHidden(!ready)
    }

    private func buildWall(_ request: WallRequest, timeline: PersonTimeline) async {
        guard request.height >= 12, request != wallHang?.request else { return }
        let gallery = await Task.detached(priority: .userInitiated) {
            PeopleWallGallery(timeline: timeline, height: CGFloat(request.height))
        }.value
        guard !Task.isCancelled, showsWall, content?.id == request.contentID else { return }
        let previous = wallHang?.frontPhoto ?? currentPhoto(in: timeline)
        guard let index = timeline.pickIndex(near: previous) else { return }
        let hang = WallHang(request: request, gallery: gallery, index: index, zoom: wallHang?.zoom ?? 1)
        withAnimation(Motion.fade) { wallHang = hang }
    }

    /// "With…", or who is picked: their face and name, plus how many more. Opens the constellation.
    private func withPill(named: [PersonInfo]) -> some View {
        let picked = together.ids.compactMap { id in named.first { $0.id == id } }
        let names = PeopleNames.joined(picked.map(\.displayName))
        return Button {
            showingWith = true
        } label: {
            HStack(spacing: 6) {
                if let first = picked.first {
                    PersonAvatar(personId: first.id, size: 34)
                        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                    Text(picked.count > 1 ? "\(first.displayName) +\(picked.count - 1)" : first.displayName)
                } else {
                    Text("With…")
                }
            }
            .font(.footnote.weight(.bold))
            .lineLimit(1)
            .padding(.leading, picked.isEmpty ? 12 : 5)
            .padding(.trailing, 12)
            .frame(minHeight: Tokens.tapTarget)
            .barGlass(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(picked.isEmpty ? "With…" : "With \(names)")
        .accessibilityHint("Choose people photographed together")
    }

    /// `compact`: drawn smaller beside the portrait's caption, with the same touch height.
    private func viewSwitch(wall: Bool, timeline: PersonTimeline?, compact: Bool = false) -> some View {
        HStack(spacing: compact ? 0 : 2) {
            PeopleSegment(title: "Portrait", selected: !wall, compact: compact) {
                switchView(toWall: false, timeline: timeline)
            }
            PeopleSegment(title: "Wall", selected: wall, compact: compact) {
                switchView(toWall: true, timeline: timeline)
            }
        }
        .padding(.horizontal, 3)
        .background { Color.clear.barGlass(Capsule()).frame(height: compact ? 32 : nil) }
    }

    private func switchView(toWall wall: Bool, timeline: PersonTimeline?) {
        guard showsWall != wall else { return }
        Haptics.tick()
        playing = false
        if !wall, let photo = wallHang?.frontPhoto, let index = timeline?.pickIndex(near: photo) {
            move(to: index)
        }
        withAnimation(Motion.fade) {
            showsWall = wall
            if !wall { wallHang = nil }
        }
    }

    private var isActivePage: Bool {
        if inSearchStack { return router.showSearch && router.searchPath.last == .people(initialPerson) }
        let section = stackSection ?? router.section
        guard router.section == section else { return false }
        let route = router.paths[section]?.last
        return pushed ? route == .people(initialPerson) : route == nil
    }

    private func acceptFocus() {
        guard isActivePage, let id = router.peopleFocus else { return }
        router.peopleFocus = nil
        select(id)
    }

    private func select(_ id: String) {
        playing = false
        showingAll = false
        showingWith = false
        if selection != id || together.limits {
            together = .init()
            rulerMonths = false
        }
        if content?.request.personID == id, let timeline = content?.timeline {
            move(to: max(0, timeline.picks.count - 1))
        }
        selection = id
    }

    private func load(_ request: LoadRequest) async {
        playing = false
        do {
            if content?.request.personID != request.personID {
                // The first portrait should be the right one at once: it won't change while it is on screen.
                let known = try await session.people.timelineAssets(for: request.personID)
                try Task.checkCancellation()
                await findOpeningFaces(known.entries, for: request)
            }
            try await show(request, remember: true)
        } catch {
            if !Task.isCancelled && content?.request != request { failedRequest = request }
        }
    }

    /// Looks for the faces in the newest month, for a second at most.
    private func findOpeningFaces(_ entries: [PersonAsset], for request: LoadRequest) async {
        let photos = await Task.detached(priority: .userInitiated) {
            FaceWindow.opening(entries.filter { !request.removedIDs.contains($0.id) })
        }.value
        guard !photos.isEmpty else { return }
        let people = session.people
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await people.lookUpFaces(of: request.personID, in: photos) }
            group.addTask { try? await Task.sleep(for: .seconds(1)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Builds the page from the photos and face positions known now. The month on screen keeps what it shows.
    private func show(_ request: LoadRequest, remember: Bool) async throws {
        while true {
            try Task.checkCancellation()
            let month = shownMonth(of: request.personID)
            let shown =
                month.flatMap { key in
                    content?.all.years.first { $0.id == key / 100 }?.months.first { $0.id == key }?.assets
                } ?? []
            let known = try await session.people.timelineAssets(for: request.personID, keeping: shown)
            let filter = together
            let built = await Task.detached(priority: .userInitiated) {
                let visible = known.entries.filter { !request.removedIDs.contains($0.id) }
                return Content(
                    request: request, faceCount: known.faceCount, withheldMonth: known.withheld ? month : nil,
                    all: PersonTimeline(assets: visible), together: filter)
            }.value
            try Task.checkCancellation()
            guard together == filter, shownMonth(of: request.personID) == month else { continue }
            install(built, remember: remember)
            return
        }
    }

    private func shownMonth(of personID: String) -> Int? {
        guard let content, content.request.personID == personID else { return nil }
        let photo = wallHang?.frontPhoto ?? currentPhoto(in: content.timeline)
        return photo.map { LocalClock.monthKey($0.asset.localDate) }
    }

    // MARK: Faces near the portrait

    /// Nil while there is nothing to ask for here. The wall asks for its own (`PeopleWallFaces`).
    private func faceRequest(_ current: Content?) -> FaceRequest? {
        guard isActivePage, !showsWall, let current, let photo = currentPhoto(in: current.timeline) else { return nil }
        return FaceRequest(
            load: current.request, together: current.together,
            month: LocalClock.monthKey(photo.asset.localDate), playing: playing)
    }

    /// Asks for the face positions of the month on screen and those next to it, and brings them into the page.
    private func findFaces(_ request: FaceRequest?) async {
        guard let request else { return }
        do {
            // Passing a month on the ruler isn't looking at it.
            try await Task.sleep(for: .milliseconds(300))
            try await showNewFaces(request)
            guard let timeline = content?.timeline else { return }
            let months = timeline.years.flatMap(\.months)
            for photos in FaceWindow.batches(months, around: [request.month]) {
                await session.people.lookUpFaces(of: request.load.personID, in: photos)
                try Task.checkCancellation()
                try await showNewFaces(request)
            }
        } catch {
            // Canceled, or the photos couldn't be loaded: the page stays as it is.
        }
    }

    private func showNewFaces(_ request: FaceRequest) async throws {
        // Play steps through the picks it started with.
        guard !request.playing, let content, content.request == request.load else { return }
        let hasNew = session.people.faceCount(for: request.load.personID) != content.faceCount
        let canRelease = content.withheldMonth.map { $0 != request.month } ?? false
        if hasNew || canRelease { try await show(request.load, remember: false) }
    }

    private func toggleTogether(_ id: String) {
        playing = false
        if let index = together.ids.firstIndex(of: id) {
            together.ids.remove(at: index)
        } else {
            together.ids.append(id)
        }
    }

    /// Rebuilds the shown timeline after the With · Only filter changes.
    private func applyTogether() async {
        guard let content, content.together != together else { return }
        let filter = together
        let built = await Task.detached(priority: .userInitiated) {
            Content(
                request: content.request, faceCount: content.faceCount, withheldMonth: content.withheldMonth,
                all: content.all, together: filter)
        }.value
        guard !Task.isCancelled, together == filter, self.content?.id == content.id else { return }
        install(built)
    }

    /// `remember`: the photos themselves may be new, not only their face positions.
    private func install(_ built: Content, remember: Bool = true) {
        // Keep the pick on screen; if it's not in the new picks, stay at that point in time.
        let samePerson = content?.request.personID == built.request.personID
        let previous = samePerson ? (wallHang?.frontPhoto ?? currentPhoto(in: content?.timeline)) : nil
        // A photo the page was left on is where it opens again.
        let opened = router.peoplePicture.flatMap { $0.personID == built.request.personID ? $0.photo.id : nil }
        let same = samePerson ? nil : built.timeline.picks.firstIndex { $0.id == opened }
        pickIndex = same ?? built.timeline.pickIndex(near: previous) ?? 0
        if !samePerson || content?.together != built.together { heldMonth = nil }
        playing = false  // Play steps through one set of picks; a new set ends it.
        failedRequest = nil
        if remember { session.remember(built.viewerAssets) }
        if showsWall && built.timeline.picks.isEmpty {
            withAnimation(Motion.fade) {
                showsWall = false
                wallHang = nil
                content = built
            }
        } else {
            content = built
        }
    }

    private func currentPick(in timeline: PersonTimeline?) -> PersonTimeline.Pick? {
        heldMonth == nil ? timeline?.picks[safe: pickIndex] : nil
    }

    private func currentPhoto(in timeline: PersonTimeline?) -> PersonAsset? {
        guard let timeline else { return nil }
        if let heldMonth {
            return timeline.years.first { $0.id == heldMonth / 100 }?.months.first { $0.id == heldMonth }?.assets.last
        }
        return currentPick(in: timeline)?.photo ?? timeline.assets.last
    }

    /// `quick`: a short crossfade, for flipping through picks on the ruler.
    private func move(to index: Int, duringPlay: Bool = false, quick: Bool = false) {
        fadeDuration = duringPlay ? 0.7 : quick ? 0.15 : 0.3
        heldMonth = nil
        pickIndex = index
    }

    private func step(_ direction: Int, in timeline: PersonTimeline) {
        playing = false
        let next: Int?
        if let heldMonth {
            next =
                direction > 0
                ? timeline.picks.firstIndex { Self.monthKey($0) > heldMonth }
                : timeline.picks.lastIndex { Self.monthKey($0) < heldMonth }
        } else {
            next = pickIndex + direction
        }
        guard let next, timeline.picks.indices.contains(next) else { return }
        move(to: next)
    }

    /// The picks Play steps through: all of them, or only the shown year's while the ruler shows months.
    private func playRange(in timeline: PersonTimeline) -> ClosedRange<Int>? {
        guard let last = timeline.picks.indices.last else { return nil }
        guard rulerMonths, let year = currentPhoto(in: timeline).map({ LocalClock.year($0.asset.localDate) }) else {
            return 0...last
        }
        guard let first = timeline.picks.firstIndex(where: { Self.monthKey($0) / 100 == year }),
            let end = timeline.picks.lastIndex(where: { Self.monthKey($0) / 100 == year })
        else { return nil }
        return first...end
    }

    private func play(_ timeline: PersonTimeline) async {
        guard let range = playRange(in: timeline) else { playing = false; return }
        if let heldMonth {
            let next = timeline.picks.indices.first {
                range.contains($0) && Self.monthKey(timeline.picks[$0]) > heldMonth
            }
            move(to: next ?? range.lowerBound, duringPlay: true)
        } else if pickIndex >= range.upperBound || pickIndex < range.lowerBound {
            move(to: range.lowerBound, duringPlay: true)
        }
        let last = range.upperBound
        while pickIndex < last {
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            guard playing, !Task.isCancelled else { return }
            move(to: pickIndex + 1, duringPlay: true)
        }
        playing = false
    }

    /// The photo a face on Home opened the page with, while it is on its way and until the person's photos are there.
    private func pictured(_ person: PersonInfo, request: LoadRequest?) -> PersonAsset? {
        guard let picture = router.peoplePicture, picture.personID == person.id, failedRequest != request,
            !session.actions.removedIDs.contains(picture.photo.id)
        else { return nil }
        let isWaiting = content?.request.personID != person.id
        return isWaiting || (isArriving && router.tilePhotoAway == picture.photo.id) ? picture.photo : nil
    }

    private func portrait(
        person: PersonInfo, title: String?, photo: PersonAsset, timeline: PersonTimeline?,
        layout: PeoplePortraitLayout, top: CGFloat
    ) -> some View {
        PeoplePortrait(
            person: person, title: title ?? person.displayName, photo: photo,
            favorite: photo.id == currentPick(in: timeline)?.id && currentPick(in: timeline)?.reason == .favorite,
            adjustable: (timeline?.picks.count ?? 0) > 1, flightAnchor: flightAnchor,
            layout: layout, top: top, sharpens: !playing,
            fade: reduceMotion ? nil : .easeInOut(duration: fadeDuration),
            stop: { playing = false },
            open: { open(photo) },
            step: { if let timeline { step($0, in: timeline) } }
        ) {
            if hasCompany(person) { withOnlySwitch(compact: layout != .beside) }
            if GalleryWallOption.isAvailable, let timeline, timeline.wallSubtitle != nil {
                viewSwitch(wall: false, timeline: timeline, compact: layout != .beside)
            }
        }
    }

    @ViewBuilder
    private func portrait(
        person: PersonInfo?, title: String?, request: LoadRequest?,
        timeline: PersonTimeline?, layout: PeoplePortraitLayout, top: CGFloat
    ) -> some View {
        if let person {
            // First the photo from the Home tile, until the page has found its own. The face stays where it is.
            if let photo = pictured(person, request: request) ?? currentPhoto(in: timeline) {
                portrait(person: person, title: title, photo: photo, timeline: timeline, layout: layout, top: top)
            } else if timeline != nil {
                VStack(spacing: 14) {
                    Text(together.limits ? "No photos like this" : "No photos of \(person.displayName)")
                        .font(.headline).foregroundStyle(Tokens.textSecondary)
                    // The way back when Only leaves nothing.
                    if together.limits { withOnlySwitch() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if failedRequest == request {
                portraitMessage("Couldn't load photos of \(person.displayName)") { retry += 1 }
            } else {
                PeoplePortraitLoading(person: person).id(person.id)
            }
        } else if session.people.isLoading || (!session.people.loaded && session.people.error == nil) {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Loading people")
        } else if session.people.error != nil {
            portraitMessage("Couldn't load people") { Task { await session.people.load() } }
        } else {
            portraitMessage("No named people")
        }
    }

    /// Whether anyone else is ever in this person's photos. If not, With and Only are the same.
    private func hasCompany(_ person: PersonInfo) -> Bool {
        content?.request.personID == person.id && content?.all.partners.isEmpty == false
    }

    private func portraitMessage(_ message: String, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 12) {
            Text(message).font(.headline).foregroundStyle(Tokens.textSecondary)
            if let retry { Button("Try again", action: retry).buttonStyle(GlassPillStyle()) }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func recents(_ named: [PersonInfo], current: String?) -> some View {
        let recent = PeopleRecents.row(named: named, recentIDs: recentIDs)
        return HStack(spacing: 4) {
            ForEach(recent) { person in
                let selected = person.id == current
                Button {
                    Haptics.tick()
                    select(person.id)
                } label: {
                    PersonAvatar(personId: person.id, size: Tokens.tapTarget)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(selected ? 1 : 0.3), lineWidth: selected ? 2 : 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(person.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Button {
                playing = false
                showingAll = true
            } label: {
                Text("All \(named.count.formatted())")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 9)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                    .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                    .barGlass(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("All \(named.count.formatted()) named people")
        }
        .padding(.horizontal, 6)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .gesture(PeopleTouchDown { playing = false })
    }

    private static func monthKey(_ pick: PersonTimeline.Pick) -> Int {
        LocalClock.monthKey(pick.photo.asset.localDate)
    }

    /// The ruler with Play at its leading end. See `PeopleRuler` for taps and drags.
    private func yearRuler(person: PersonInfo, timeline: PersonTimeline) -> some View {
        let photoMonth = currentPhoto(in: timeline).map { LocalClock.monthKey($0.asset.localDate) }
        let year = photoMonth.map { $0 / 100 }
        let openYear = rulerMonths ? year : nil
        return HStack(spacing: 8) {
            orb(
                playing ? "pause.fill" : "play.fill",
                label: playing
                    ? "Pause"
                    : openYear != nil
                        ? "Play \(person.displayName) in \(String(year ?? 0))"
                        : "Play \(person.displayName) over the years"
            ) {
                playing.toggle()
            }
            PeopleRuler(
                timeline: timeline, photoMonth: photoMonth, openYear: openYear,
                anchor: rulerAnchor.flatMap { $0.year == openYear ? $0.x : nil },
                showYear: { showYear($0, in: timeline) },
                showMonth: { show(month: $0, in: timeline) },
                setOpen: { year, anchor in
                    rulerAnchor = year.flatMap { y in anchor.map { (y, $0) } }
                    setRulerMonths(year != nil)
                },
                touched: { playing = false })
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
    }

    private func showYear(_ year: Int, in timeline: PersonTimeline) {
        playing = false
        if let first = timeline.picks.firstIndex(where: { Self.monthKey($0) / 100 == year }) {
            move(to: first, quick: true)
        } else if let last = timeline.years.first(where: { $0.id == year })?.months.last {
            fadeDuration = 0.15
            heldMonth = last.id
        }
    }

    private func setRulerMonths(_ on: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { rulerMonths = on }
    }

    private func show(month key: Int, in timeline: PersonTimeline) {
        playing = false
        if let first = timeline.picks.firstIndex(where: { Self.monthKey($0) == key }) {
            move(to: first, quick: true)
        } else {
            fadeDuration = 0.15
            heldMonth = key
        }
    }

    /// "Photographed with · 37" (or "With Leo & Nana"), the With · Only switch, and the faces.
    private func companions(person: PersonInfo, all: PersonTimeline, named: [PersonInfo], otherNames: [String])
        -> some View
    {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        !together.limits
                            ? "Photographed with · \(all.partners.count.formatted())"
                            : together.only
                                ? PeopleNames.with(person.displayName, otherNames, only: true)
                                : "With " + PeopleNames.joined(otherNames)
                    )
                    .capsLabel()
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    Text(
                        !together.limits
                            ? "Tap faces to see photos together"
                            : together.only ? "No one else named in the photo" : "Others can be in them too"
                    )
                    .font(.caption).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                withOnlySwitch()
            }
            .padding(.horizontal, 16)
            PeopleHalo(
                owner: person, partners: all.partners, people: named, picked: together.ids,
                toggle: toggleTogether, open: select)
        }
        .padding(.top, 18)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: together)
    }

    private func withSheet(person: PersonInfo, all: PersonTimeline, named: [PersonInfo], otherNames: [String])
        -> some View
    {
        NavigationStack {
            ScrollView {
                companions(person: person, all: all, named: named, otherNames: otherNames)
                    .padding(.bottom, 24)
            }
            .background { AmbientBackground() }
            .navigationTitle("With…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingWith = false }
                        .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                }
            }
        }
    }

    private func withOnlySwitch(compact: Bool = false) -> some View {
        WithOnlySwitch(only: together.only, compact: compact) {
            playing = false
            together.only = $0
        }
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home, !showsWall else { return nil }
        return { backToTile() }
    }

    /// The portrait returns into the tile when this person's face is on it.
    private func backToTile() {
        playing = false
        let named = session.people.named
        let id = (named.first { $0.id == selection ?? initialPerson } ?? named.first)?.id
        guard let id, let photo = currentPhoto(in: content?.timeline), content?.request.personID == id else {
            return router.leave(nil, from: flightAnchor, reduceMotion: reduceMotion)
        }
        // The tile goes on with this person and photo, so that there is somewhere to land.
        session.people.keepPortrait(photo, for: id)
        var tile = router.tile(of: .peopleOverTime, part: id)
        if tile == nil, router.tile(of: .peopleOverTime) != nil {
            let new = SpellTile()
            router.register(new, of: .peopleOverTime, part: id)
            tile = new
        }
        if photo.asset.isImage { tile?.awaited = photo.id }
        router.leave(tile, from: flightAnchor, reduceMotion: reduceMotion)
    }

    @ViewBuilder private var backOrb: some View {
        if pushed {
            BackOrb(action: backAction)
        } else {
            HomeOrb { router.go(.home) }
        }
    }

    private func wallBottomBar(contentID: UUID?) -> some View {
        let hang = wallHang.flatMap { $0.request.contentID == contentID ? $0 : nil }
        return HStack(spacing: 8) {
            backOrb
            if let hang {
                LivePortraitsRuler(map: hang.gallery.scrub, state: hang.state)
                    .id(hang.request)
            } else {
                Spacer(minLength: 0)
            }
            orb("square.and.arrow.up", label: "Share photo") {
                if let photo = hang?.frontPhoto { share.share([photo.id], client: session.client) }
            }
            .disabled(hang == nil || share.preparing)
            .opacity(hang == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background {
            LinearGradient(
                colors: [Color(hex: 0x1E130E), Color(hex: 0x100A08)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(LivePortraitGalleryStyle.gilt).frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    private func bottomBar(person: PersonInfo?, who: String?, timeline: PersonTimeline?) -> some View {
        let photo = currentPhoto(in: timeline)
        return HStack(spacing: 8) {
            backOrb
            Spacer(minLength: 0)
            if let person, let photo,
                let year = timeline?.years.first(where: { $0.id == LocalClock.year(photo.asset.localDate) })
            {
                let monthKey = LocalClock.monthKey(photo.asset.localDate)
                // With the ruler on months, the pill counts and opens that month.
                let month = rulerMonths ? year.months.first { $0.id == monthKey } : nil
                let when = month.map { _ in LocalClock.string(photo.asset.localDate, .monthYear) } ?? String(year.id)
                let count = month?.assets.count ?? year.count
                Button {
                    playing = false
                    Haptics.tick()
                    let page = Route.personYear(
                        personId: person.id, year: year.id, month: monthKey % 100, with: together)
                    if inSearchStack { router.searchPath.append(page) } else { router.push(page) }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(count.formatted()) \(count == 1 ? "photo" : "photos")").monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                }
                .buttonStyle(GlassPillStyle())
                .accessibilityLabel("\(who ?? person.displayName) in \(when), \(SpellSubtitle.photoCount(count))")
                .accessibilityHint(
                    month == nil ? "Opens the photos from this year" : "Opens the photos from this year at this month")
            }
            Spacer(minLength: 0)
            TimelineOrb(label: "All photos") { openAllPhotos(photo) }
                .disabled(photo == nil)
                .opacity(photo == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// Top right, like on the other spell pages; the faces already fill the first line.
    private func shareButton(_ photo: PersonAsset) -> some View {
        Button {
            playing = false
            Haptics.tap()
            share.share([photo.id], client: session.client)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(share.preparing)
        .padding(.trailing, 14)
        .accessibilityLabel(photo.asset.isImage ? "Share photo" : "Share video")
    }

    private func orb(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func open(_ photo: PersonAsset) {
        playing = false
        guard let content else { return }
        router.openViewer(photo.asset, in: content.viewerAssets)
    }

    /// The photo on show flies into its tile.
    private func openAllPhotos(_ photo: PersonAsset?) {
        guard let photo else { return }
        playing = false
        Haptics.tick()
        // Over Search there is no section underneath to fly into.
        if inSearchStack { return router.openAllPhotos(at: photo.asset, inSearchStack: true) }
        router.flyToAllPhotos(
            photo.asset, from: flightAnchor, cornerRadius: flightAnchor.cornerRadius,
            leaving: .blur(thumbhash: photo.asset.thumbhash),
            timeline: session.timeline, reduceMotion: reduceMotion)
    }
}

/// Asks for the face positions near the middle of the wall. A view of its own, so that scrolling doesn't redraw the page.
/// The wall uses them the next time it is hung: a different portrait would move the ones around it.
private struct PeopleWallFaces: View {
    let personID: String
    let timeline: PersonTimeline
    let hang: PeopleView.WallHang
    @Environment(Session.self) private var session

    var body: some View {
        let front = hang.frontPhoto
        Color.clear
            .task(id: front.map { LocalClock.monthKey($0.asset.localDate) }) {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                guard let front, let index = timeline.pickIndex(near: front) else { return }
                // About what an iPad shows on each side.
                let near = timeline.picks[max(0, index - 6)...min(timeline.picks.count - 1, index + 6)]
                let shown = Set(near.map { LocalClock.monthKey($0.photo.asset.localDate) })
                for photos in FaceWindow.batches(timeline.years.flatMap(\.months), around: shown) {
                    guard !Task.isCancelled else { return }
                    await session.people.lookUpFaces(of: personID, in: photos)
                }
            }
    }
}

private struct PeopleDirectory: View {
    let people: [PersonInfo]
    let selectedID: String?
    let select: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(Session.self) private var session
    @State private var ranked: [PersonInfo]?
    @State private var query = ""

    var body: some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = ranked ?? people
        let results = search.isEmpty ? source : source.filter { $0.name.localizedStandardContains(search) }
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
                    ForEach(results) { person in
                        Button {
                            Haptics.tick()
                            select(person.id)
                        } label: {
                            VStack(spacing: 4) {
                                PersonAvatar(personId: person.id, size: 56)
                                    .overlay {
                                        if person.id == selectedID { Circle().strokeBorder(.white, lineWidth: 2) }
                                    }
                                Text(person.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                                Text(person.assetCount.formatted()).font(.caption2).foregroundStyle(
                                    Tokens.textSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(person.displayName), \(SpellSubtitle.photoCount(person.assetCount))")
                        .accessibilityAddTraits(person.id == selectedID ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .background { AmbientBackground() }
            .navigationTitle("All people")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search people")
            .task(id: people) {
                let updated = await session.people.directoryPeople()
                guard !Task.isCancelled else { return }
                ranked = updated
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                }
            }
        }
    }
}

/// Everyone this person is photographed with, under the ruler: a cloud of faces sized by photos together, biggest
/// first. Tap faces to pick several: the page then shows only photos with them (With) or of exactly them (Only);
/// picked faces get a ring and their name. Long-press opens that person's own page.
private struct PeopleHalo: View {
    let owner: PersonInfo
    let partners: [PersonTimeline.Partner]
    let people: [PersonInfo]
    let picked: [String]
    let toggle: (String) -> Void
    let open: (String) -> Void

    var body: some View {
        let byID = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let everyone = partners.compactMap { partner in byID[partner.id].map { (person: $0, count: partner.count) } }
        if let largest = everyone.first?.count {
            CenteredFlowLayout(spacing: 2, rowSpacing: 10) {
                ForEach(everyone, id: \.person.id) { entry in
                    face(
                        entry.person, count: entry.count,
                        size: (32 + 28 * sqrt(CGFloat(entry.count) / CGFloat(largest))).rounded())
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 10)
            .animation(.easeInOut(duration: 0.2), value: picked)
        }
    }

    private func face(_ person: PersonInfo, count: Int, size: CGFloat) -> some View {
        let on = picked.contains(person.id)
        let dimmed = !picked.isEmpty && !on
        return Button {
            Haptics.tick()
            toggle(person.id)
        } label: {
            PersonAvatar(personId: person.id, size: size)
                .overlay { Circle().strokeBorder(.white.opacity(on ? 1 : 0.4), lineWidth: on ? 2.5 : 1) }
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, .white)
                            .offset(x: 3, y: 2)
                    }
                }
                .overlay(alignment: .bottom) {
                    if on {
                        Text(person.displayName)
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.black)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background { Capsule().fill(.white) }
                            .offset(y: 12)
                    }
                }
                .opacity(dimmed ? 0.55 : 1)
                .frame(width: max(Tokens.tapTarget, size + 8), height: max(Tokens.tapTarget, size + 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                open(person.id)
            } label: {
                Label("Open \(person.displayName)", systemImage: "person.crop.circle")
            }
        }
        .zIndex(on ? 1 : 0)
        .accessibilityLabel("\(person.displayName), \(SpellSubtitle.photoCount(count)) with \(owner.displayName)")
        .accessibilityHint(
            on ? "Removes \(person.displayName) from the filter" : "Shows photos with \(person.displayName)"
        )
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityAction(named: "Open \(person.displayName)") { open(person.id) }
    }
}

/// Wraps its views into rows like text, each row centered, views centered vertically in their row.
private struct CenteredFlowLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: Range<Int>, width: CGFloat, height: CGFloat)] {
        var result: [(Range<Int>, CGFloat, CGFloat)] = []
        var start = 0, rowWidth: CGFloat = 0, rowHeight: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let extra = index == start ? size.width : spacing + size.width
            if index > start, rowWidth + extra > width {
                result.append((start..<index, rowWidth, rowHeight))
                start = index
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += extra
                rowHeight = max(rowHeight, size.height)
            }
        }
        if start < subviews.count { result.append((start..<subviews.count, rowWidth, rowHeight)) }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + rowSpacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: width.isFinite ? width : widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }
}

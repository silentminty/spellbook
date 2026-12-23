import SwiftUI

/// The Trips spell's page: the pop-up map of one trip. It opens on the whole trip; a date zooms
/// in on that day, and Play goes through them. The month strip switches trips.
struct TripView: View {
    let initialTripID: UUID?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var browsedTripID: UUID?
    @State private var content: Content?
    @State private var library: TripSuggestions.Library?
    @State private var generation = 0
    @State private var adding = false
    @State private var editing: SavedTrip?
    @State private var pickingFriends: SavedTrip?
    @State private var choosingPhotos: SavedTrip?
    @State private var removing: UUID?
    @State private var error: String?
    private struct NoticeKey: Equatable {
        let generation: Int
        let saved: [SavedTrip]
        let hidden: Set<String>
    }
    private struct ContentKey: Equatable {
        let trip: SavedTrip
        let generation: Int
        let online: Bool
    }
    private struct Selection: Equatable {
        let generation: Int
        let saved: [SavedTrip]
        let id: UUID?
    }
    @State private var tab = Tab.whole
    /// A trip the app noticed since the last one you added.
    @State private var noticed: TripChoice?
    @State private var checking: SavedTrip?
    @State private var degrees = 8.0
    @State private var dragStart: Double?
    @State private var playing = false

    private enum Tab: Hashable {
        case whole
        /// A day of the trip, by its key.
        case day(Int)
        case friends
    }

    private nonisolated struct Content: Sendable {
        let trips: [SavedTrip]
        let story: TripStory.Saved
        let whole: TripScene
        /// Days worth a closer look, by day key.
        let close: [Int: TripScene]
        let strip: TripStripMap

        var hasWhole: Bool { story.days.count > 1 }
        var tabs: [Tab] {
            (hasWhole ? [.whole] : []) + story.days.map { .day($0.dayKey) } + (story.friends.isEmpty ? [] : [.friends])
        }

        func day(_ tab: Tab) -> TripStory.Saved.Day? {
            guard case .day(let key) = tab else { return nil }
            return story.days.first { $0.dayKey == key }
        }

        func scene(_ tab: Tab) -> TripScene { day(tab).flatMap { close[$0.dayKey] } ?? whole }
    }

    private nonisolated struct Request: Equatable, Sendable {
        let ready: Bool
        let revision: Int
        let removed: Set<String>
    }

    private var currentContent: Content? {
        guard let content, session.trips.trips.contains(where: { $0.id == content.story.trip.id }) else { return nil }
        return content
    }

    var body: some View {
        let request = Request(ready: session.library.state == .ready, revision: session.library.revision,
                              removed: session.actions.removedIDs)
        let selection = Selection(generation: generation, saved: session.trips.trips, id: browsedTripID ?? initialTripID)
        ZStack {
            if let content = currentContent {
                if typeSize.isAccessibilitySize {
                    ScrollView { page(content, boardHeight: 300) }.scrollIndicators(.hidden)
                } else {
                    page(content, boardHeight: nil)
                }
            } else if let library, session.trips.trips.isEmpty {
                TripChooser(generation: generation, library: library, open: open)
            } else {
                ProgressView().accessibilityLabel("Loading trip")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .background {
            ZStack {
                AmbientBackground()
                RadialGradient(colors: [Color(hex: 0x1D6470).opacity(0.75), .clear], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 330)
            }
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .task(id: request) {
            guard request.ready else { return session.library.ensureLoaded() }
            let assets = session.library.assets
            let index = await Task.detached {
                await TripSuggestions.prepare(request.removed.isEmpty ? assets : assets.filter { !request.removed.contains($0.id) })
            }.value
            guard !Task.isCancelled else { return }
            library = index
            generation += 1
        }
        .task(id: selection) { await rebuild(selection) }
        .onChange(of: selection.saved.map(\.id)) { _, ids in
            if let id = content?.story.trip.id, !ids.contains(id) { playing = false }
            if let removing, !ids.contains(removing) { self.removing = nil }
        }
        .sheet(isPresented: $adding) {
            if let library { TripChooser(generation: generation, library: library, isSheet: true, open: open) }
        }
        .sheet(item: $checking) { trip in
            if let library { TripEditor(trip: trip, editing: false, generation: generation, library: library, open: open) }
        }
        .task(id: NoticeKey(generation: generation, saved: session.trips.trips, hidden: session.trips.hiddenSuggestions)) { await notice() }
        .task(id: content.map { ContentKey(trip: $0.story.trip, generation: generation, online: app.network.isOnline) }) { await prepareMaps() }
        .sheet(item: $editing) { trip in
            if let library { TripEditor(trip: trip, editing: true, generation: generation, library: library, open: open) }
        }
        .sheet(item: $pickingFriends) { trip in
            if let library {
                TripFriendsPicker(trip: trip, library: library) { picked in
                    var updated = trip
                    updated.addedAssetIDs = picked
                    updated.removedAssetIDs.subtract(picked)
                    try session.trips.update(updated)
                }
            }
        }
        .sheet(item: $choosingPhotos) { trip in
            if let library {
                TripPhotoChooser(trip: trip, library: library) { removed in
                    var updated = trip
                    updated.removedAssetIDs = removed
                    try session.trips.update(updated)
                }
            }
        }
        .confirmationDialog("Remove trip?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { id in
            Button("Remove trip", role: .destructive) {
                guard session.trips.trips.contains(where: { $0.id == id }) else { return }
                do { try session.trips.remove(id) } catch { self.error = error.localizedDescription }
            }
        } message: { _ in Text("Your photos stay in Immich.") }
        .alert("Couldn’t change the trip", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .task(id: session.timeline.revision) { session.library.ensureLoaded() }
        .task(id: playing) { await play() }
        .onDisappear { playing = false }
    }

    private func page(_ content: Content, boardHeight: CGFloat?) -> some View {
        VStack(spacing: 14) {
            heading(content)
            if let noticed { noticeLine(noticed) }
            boardArea(content).frame(height: boardHeight)
            tabDetails(content)
            HStack(spacing: 4) {
                if content.hasWhole { playButton }
                dayTabs(content)
            }
            .padding(.leading, content.hasWhole ? 16 : 0)
        }
        .padding(.top, 12).padding(.bottom, 12)
    }

    // MARK: Heading

    private func heading(_ content: Content) -> some View {
        let story = content.story
        return VStack(alignment: .leading, spacing: 4) {
            Text(story.name).titleStyle(46).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.trailing, 108)
                .accessibilityAddTraits(.isHeader)
            Text("\(story.trip.label) · \(SpellSubtitle.photoCount(story.photoCount))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                GlassIconButton(systemName: "plus", label: "Add a trip") { playing = false; adding = true }
                Menu {
                    Button("Edit trip", systemImage: "pencil") { playing = false; editing = story.trip }
                    Button("Choose photos", systemImage: "photo.stack") { playing = false; choosingPhotos = story.trip }
                    Button("Photos from friends", systemImage: "person.2") { playing = false; pickingFriends = story.trip }
                    Button("Remove trip", systemImage: "trash", role: .destructive) { playing = false; removing = story.trip.id }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Circle())
                }
                .buttonStyle(.plain).glassCircle(fill: 0.12)
                .accessibilityLabel("Trip options")
            }
        }
        .padding(.horizontal, 20)
    }

    /// "Been somewhere? Porto, Aug 10–12"
    private func noticeLine(_ choice: TripChoice) -> some View {
        let trip = SavedTrip(name: choice.name, startDay: choice.suggestion.startDay, endDay: choice.suggestion.endDay)
        let dates = LocalClock.dayRange(start: trip.start, end: trip.end, showsYear: false)
        return HStack(spacing: 0) {
            Button { playing = false; checking = trip } label: {
                Text("Been somewhere? \(Text("\(choice.name), \(dates)").fontWeight(.bold).foregroundStyle(.white))")
                    .font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(2)
                    .frame(minHeight: Tokens.tapTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Checks this trip before adding it")
            Button {
                do { try session.trips.hideSuggestion(choice.id) } catch { self.error = error.localizedDescription }
            } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Tokens.textSecondary)
                    .frame(width: Tokens.tapTarget, height: Tokens.tapTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Don’t suggest \(choice.name)")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, -10)
    }

    // MARK: Board

    private func boardArea(_ content: Content) -> some View {
        GeometryReader { g in
            // Raised photos stand above the board, so it sits a little low in its space.
            let width = max(1, min(g.size.width * 0.94, g.size.height * 1.2, 760))
            let scene = content.scene(tab)
            let close = scene.id != content.whole.id
            ZStack {
                TripBoardView(scene: scene, width: width, degrees: degrees, shown: close ? scene.stands : standing(content),
                              selected: close ? nil : raised(content)?.id, day: close ? nil : content.day(tab)?.dayKey,
                              drawing: playing) { stand in
                    // Up close a photo opens; on the whole trip it goes to its day.
                    if close { playing = false; router.openViewer(stand.cover, in: content.story.assets) } else { select(.day(stand.dayKey)) }
                }
                .id("\(content.story.trip.id)-\(scene.id)")
                .transition(zoom(close: close, content: content))
            }
            .position(x: g.size.width / 2, y: g.size.height * 0.56)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(turn)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(content.scene(tab).id == content.whole.id ? "Map of the trip" : "Map of the day")
    }

    /// A day's map grows out of its place on the whole trip's map, which grows past the edges at the same time.
    private func zoom(close: Bool, content: Content) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        guard close else { return .scale(scale: 1.7).combined(with: .opacity) }
        let point = raised(content).map { TripBoard.project($0.point, degrees: degrees) }
        let anchor = point.map { UnitPoint(x: $0.x / TripBoard.size.width, y: $0.y / TripBoard.size.height) } ?? .center
        return .scale(scale: 0.3, anchor: anchor).combined(with: .opacity)
    }

    /// The chosen day's photo on the whole trip's map.
    private func raised(_ content: Content) -> TripScene.Stand? {
        guard let day = content.day(tab) else { return nil }
        return content.whole.stands.first { $0.id == "day\(day.dayKey)" }
    }

    /// On a long trip only some days stand on the map, always including the chosen one.
    private func standing(_ content: Content) -> [TripScene.Stand] {
        let shown = Spells.thinned(content.whole.stands, max: 12)
        guard let raised = raised(content), !shown.contains(where: { $0.id == raised.id }) else { return shown }
        return shown + [raised]
    }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                let start = dragStart ?? degrees
                dragStart = start
                degrees = min(60, max(-60, start - value.translation.width * 0.3))
            }
            .onEnded { _ in dragStart = nil }
    }

    // MARK: Day

    @ViewBuilder private func tabDetails(_ content: Content) -> some View {
        let story = content.story
        switch tab {
        case .day:
            if let day = content.day(tab) { dayDetails(day, story: story) }
        case .friends:
            details(title: "From friends", subtitle: SpellSubtitle.photoCount(story.friends.count), assets: story.friends, story: story)
                .id("friends")
        case .whole:
            let cities = Set(story.parts.flatMap(\.assets).compactMap(\.city)).count
            details(title: "The whole trip", subtitle: cities > 1 ? "\(cities) places" : SpellSubtitle.photoCount(story.photoCount),
                    assets: story.assets, story: story)
                .id("whole")
        }
    }

    private func dayDetails(_ day: TripStory.Saved.Day, story: TripStory.Saved) -> some View {
        details(title: day.place ?? LocalClock.string(day.date, .weekdayLong),
                subtitle: "\(LocalClock.string(day.date, .weekdayDayMonth)) · \(SpellSubtitle.photoCount(day.assets.count))",
                assets: day.assets, story: story)
            .id(day.id)
    }

    /// What the chosen tab holds: a title, a line and a strip of its photos.
    private func details(title: String, subtitle: String, assets: [Asset], story: TripStory.Saved) -> some View {
        let title = Text(title).titleStyle(36).lineLimit(1)
        let subtitle = Text(subtitle).font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular().lineLimit(1)
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 12)
                    subtitle
                }
                VStack(alignment: .leading, spacing: 2) { title; subtitle }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(assets) { asset in
                        Button { router.openViewer(asset, in: story.assets) } label: { AssetTile(asset: asset, size: 82, radius: 12) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(asset.accessibilityLabel)
                            .contextMenu {
                                Button("Remove from trip", systemImage: "minus.circle", role: .destructive) { leaveOut(asset, of: story.trip) }
                            }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 82)
        }
        .frame(maxWidth: 640)
        .transition(.opacity)
    }

    private var playButton: some View {
        GlassIconButton(systemName: playing ? "pause.fill" : "play.fill", label: playing ? "Pause" : "Play the trip") { playing.toggle() }
    }

    private func dayTabs(_ content: Content) -> some View {
        let tabs = content.tabs
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(tabs, id: \.self) { item in
                        let on = item == tab
                        Button { select(item) } label: {
                            tabLabel(item, content: content)
                                .foregroundStyle(on ? Color(hex: 0x0B2830) : .white)
                                .frame(minWidth: 50, minHeight: Tokens.tapTarget)
                                .background { if on { Capsule().fill(.white.opacity(0.92)) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tabName(item, content: content))
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .id(item)
                    }
                }
                .background(.white.opacity(0.1), in: Capsule())
                .padding(.horizontal, 12)
                .containerRelativeFrame(.horizontal, alignment: .center) { length, _ in max(length, CGFloat(tabs.count) * 50 + 24) }
            }
            .scrollIndicators(.hidden)
            .frame(minHeight: Tokens.tapTarget)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: tab, initial: true) {
                withAnimation(reduceMotion ? nil : Motion.snappy) { proxy.scrollTo(tab, anchor: .center) }
            }
        }
    }

    @ViewBuilder private func tabLabel(_ item: Tab, content: Content) -> some View {
        switch item {
        case .whole: Image(systemName: "map.fill").font(.subheadline.weight(.heavy))
        case .friends: Image(systemName: "person.2.fill").font(.subheadline.weight(.heavy))
        case .day(let key):
            VStack(spacing: 0) {
                Text(LocalClock.string(LocalClock.dateFromDayKey(key), .monthShort)).font(.caption2.weight(.semibold)).opacity(0.75)
                Text(key % 100, format: .number).font(.subheadline.weight(.heavy)).monospacedDigit()
            }
        }
    }

    private func tabName(_ item: Tab, content: Content) -> String {
        switch item {
        case .whole: "The whole trip"
        case .friends: "From friends, \(SpellSubtitle.photoCount(content.story.friends.count))"
        case .day: content.day(item)?.accessibilityLabel ?? ""
        }
    }

    private func select(_ item: Tab) {
        playing = false
        show(item)
    }

    private func show(_ item: Tab) {
        guard tab != item else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { tab = item }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack {
            BackOrb()
            if let content = currentContent, content.trips.count > 1 {
                TripStrip(map: content.strip, current: content.story.trip.id) { id in
                    playing = false
                    browsedTripID = id
                }
            } else {
                Spacer()
            }
            TimelineOrb {
                guard let date = chosenDate else { return }
                Haptics.tick()
                withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(on: date) }
            }
            .disabled(chosenDate == nil)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// The chosen day, the trip's first day, or the day the first of the friends' photos was saved.
    private var chosenDate: Date? {
        guard let content = currentContent else { return nil }
        if case .friends = tab { return content.story.friends.first?.localDate }
        return (content.day(tab) ?? content.story.days.first)?.date
    }

    /// Draws the whole trip's route first, then steps through the days. In the middle of a trip it goes on with the next day.
    private func play() async {
        guard playing, let days = content?.story.days.map({ Tab.day($0.dayKey) }), days.count > 1 else { return }
        var next = days.firstIndex(of: tab).map { $0 + 1 } ?? 0
        if next >= days.count { next = 0 }
        if next == 0 {
            show(.whole)
            do { try await Task.sleep(for: .seconds(3.4)) } catch { return }
            guard playing else { return }
        }
        while next < days.count {
            show(days[next])
            next += 1
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard playing else { return }
        }
        playing = false
    }

    // MARK: Data

    private func open(_ id: UUID) {
        browsedTripID = id
        adding = false
        editing = nil
        checking = nil
    }

    /// Takes a photo out of the trip, with a way back. It stays in Immich.
    private func leaveOut(_ asset: Asset, of trip: SavedTrip) {
        playing = false
        var updated = trip
        updated.leaveOut(asset)
        do { try session.trips.update(updated) } catch { self.error = error.localizedDescription }
    }

    private func rebuild(_ selection: Selection) async {
        guard let library, let trip = selection.saved.first(where: { $0.id == selection.id }) ?? session.trips.last else {
            content = nil
            return
        }
        let story = await TripStory.build(trip, library: library)
        let trips = selection.saved
        let updated = await Task.detached {
            let whole = TripScene.whole(story)
            var close: [Int: TripScene] = [:]
            if story.days.count > 1 {
                for day in story.days { close[day.dayKey] = TripScene.day(day, planeIDs: story.planeIDs, in: whole) }
            }
            return Content(trips: trips, story: story, whole: whole, close: close, strip: TripStripMap(trips))
        }.value
        guard !Task.isCancelled else { return }
        let sameTrip = updated.story.trip.id == content?.story.trip.id
        withAnimation(reduceMotion || content == nil ? nil : Motion.fade) {
            content = updated
            if !sameTrip { degrees = 8 }
            if !sameTrip || !updated.tabs.contains(tab) { tab = updated.tabs.first ?? .whole }
        }
    }

    /// Makes the days' maps ahead of time, so a zoom lands on a finished one.
    private func prepareMaps() async {
        guard let content else { return }
        for board in (content.whole.sheets + content.story.days.prefix(14).compactMap { content.close[$0.dayKey]?.sheets.first }).map(\.board) {
            guard !Task.isCancelled else { return }
            guard !board.isBlank else { continue }
            // Without a connection the rest would fail too.
            guard await TripMapArt.shared.paper(for: board) != nil else { return }
        }
    }

    /// Looks for a trip after the last one you added. Never while you have none: the page suggests them all then.
    private func notice() async {
        guard let library, let last = session.trips.last else { noticed = nil; return }
        let saved = session.trips.trips, hidden = session.trips.hiddenSuggestions
        let today = LocalClock.dayKey(SpellDeckView.today())
        let states = await session.placeStates.knownStates
        let found = await TripSuggestions.suggestions(in: library, saved: saved, states: states).first {
            $0.startDay > last.endDay && $0.endDay <= today && !TripSuggestions.isHidden(startDay: $0.startDay, endDay: $0.endDay, hidden: hidden)
        }
        guard !Task.isCancelled else { return }
        guard let found else { withAnimation(Motion.fade) { noticed = nil }; return }
        let choice = await TripChoice(found, states: states).resolving(session.placeStates)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.fade) { noticed = choice }
    }
}

/// The month strip with a mark for every trip. A flick goes to the next one, a longer drag to the nearest.
private struct TripStrip: View {
    let map: TripStripMap
    let current: UUID
    let open: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the strip settles while the page is still getting the trip.
    @State private var settled: UUID?

    private var index: Int { map.stops.firstIndex { $0.id == settled ?? current } ?? 0 }

    var body: some View {
        MonthStrip(ticks: map.ticks, end: map.end, position: map.stops.indices.contains(index) ? map.stops[index].x : 0,
                   label: { x in map.nearest(x).map { map.stops[$0].label } ?? "" },
                   detent: map.nearest,
                   animation: reduceMotion ? nil : Motion.snappy,
                   drag: { _ in },
                   release: { current, rest in go(to: map.landing(from: index, current: current, rest: rest)) },
                   tap: { x in Haptics.tick(); go(to: map.tapped(from: index, at: x)) })
            .accessibilityLabel("Trips")
            .accessibilityAdjustableAction { go(to: index + ($0 == .increment ? 1 : -1)) }
            .onChange(of: current) { settled = nil }
    }

    private func go(to next: Int?) {
        guard let next, map.stops.indices.contains(next), next != index else { return }
        settled = map.stops[next].id
        open(map.stops[next].id)
    }
}

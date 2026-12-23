import SwiftUI

/// The Trips spell's page: the pop-up map of one trip. Turn it, tap a day to raise its photo, or play the trip.
struct TripView: View {
    let initialTripID: UUID?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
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
    @State private var removing = false
    @State private var error: String?
    private struct Selection: Equatable {
        let generation: Int
        let saved: [SavedTrip]
        let id: UUID?
    }
    /// A day's index, or the number of days for the From friends tab.
    @State private var selected = 0
    @State private var degrees = 8.0
    @State private var dragStart: Double?
    @State private var playing = false

    private nonisolated struct Content: Sendable {
        let trips: [SavedTrip]
        let story: TripStory.Saved
        let board: TripBoard

        /// The trip next to this one in time, or nil at either end.
        func neighbor(older: Bool) -> SavedTrip? {
            guard let i = trips.firstIndex(where: { $0.id == story.trip.id }) else { return nil }
            let next = older ? i - 1 : i + 1
            return trips.indices.contains(next) ? trips[next] : nil
        }
    }

    private nonisolated struct Request: Equatable, Sendable {
        let ready: Bool
        let revision: Int
        let removed: Set<String>
    }

    var body: some View {
        let request = Request(ready: session.library.state == .ready, revision: session.library.revision,
                              removed: session.actions.removedIDs)
        let selection = Selection(generation: generation, saved: session.trips.trips, id: browsedTripID ?? initialTripID)
        Group {
            if let content {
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
        .sheet(isPresented: $adding) {
            if let library { TripChooser(generation: generation, library: library, isSheet: true, open: open) }
        }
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
        .confirmationDialog("Remove trip?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove trip", role: .destructive) {
                guard let id = content?.story.trip.id else { return }
                do { try session.trips.remove(id) } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Your photos stay in Immich.") }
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
            boardArea(content).frame(height: boardHeight)
            if content.story.days.indices.contains(selected) {
                dayDetails(content.story.days[selected], story: content.story)
            } else if !content.story.friends.isEmpty {
                let friends = content.story.friends
                details(title: "From friends", subtitle: SpellSubtitle.photoCount(friends.count), assets: friends, story: content.story)
                    .id("friends")
            }
            dayTabs(content.story)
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
                    Button("Remove trip", systemImage: "trash", role: .destructive) { playing = false; removing = true }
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

    /// Left goes to the next older trip, right to the next newer one.
    private func tripArrows(_ content: Content) -> some View {
        HStack(spacing: 0) {
            tripArrow("chevron.left", to: content.neighbor(older: true), label: "Older trip")
            tripArrow("chevron.right", to: content.neighbor(older: false), label: "Newer trip")
        }
        .foregroundStyle(.white)
        .glassCapsule(fill: 0.12)
    }

    private func tripArrow(_ symbol: String, to trip: SavedTrip?, label: String) -> some View {
        Button {
            guard let trip else { return }
            Haptics.tick()
            playing = false
            browsedTripID = trip.id
        } label: {
            Image(systemName: symbol).font(.caption.weight(.bold))
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(trip == nil)
        .opacity(trip == nil ? 0.3 : 1)
        .accessibilityLabel(label)
        .accessibilityValue(trip.map { "\($0.name), \($0.label)" } ?? "")
    }

    // MARK: Board

    private func boardArea(_ content: Content) -> some View {
        GeometryReader { g in
            // Raised photos stand above the board, so it sits a little low in its space.
            let width = max(1, min(g.size.width * 0.94, g.size.height * 1.2, 760))
            TripBoardView(story: content.story, board: content.board, width: width, degrees: degrees,
                          shown: standing(content.story), selected: content.story.days.indices.contains(selected) ? selected : nil, select: { select($0) })
                .id(content.story.trip.id)
                .transition(.opacity)
                .position(x: g.size.width / 2, y: g.size.height * 0.56)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(turn)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of the trip")
    }

    /// On a long trip only some days stand on the map, always including the chosen one.
    private func standing(_ story: TripStory.Saved) -> [Int] {
        Array(Set(Spells.thinned(story.pinDays, max: 12) + story.pinDays.filter { $0 == selected })).sorted()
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

    private func dayTabs(_ story: TripStory.Saved) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(story.days.enumerated()), id: \.element.id) { i, day in
                        Button { select(i) } label: {
                            VStack(spacing: 0) {
                                Text(LocalClock.string(day.date, .monthShort)).font(.caption2.weight(.semibold)).opacity(0.75)
                                Text(day.dayKey % 100, format: .number).font(.subheadline.weight(.heavy)).monospacedDigit()
                            }
                                .foregroundStyle(i == selected ? Color(hex: 0x0B2830) : .white)
                                .frame(minWidth: 50, minHeight: Tokens.tapTarget)
                                .background { if i == selected { Capsule().fill(.white.opacity(0.92)) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.accessibilityLabel)
                        .accessibilityAddTraits(i == selected ? .isSelected : [])
                        .id(i)
                    }
                    if !story.friends.isEmpty {
                        let on = selected == story.days.count
                        Button { select(story.days.count) } label: {
                            Image(systemName: "person.2.fill").font(.subheadline.weight(.heavy))
                                .foregroundStyle(on ? Color(hex: 0x0B2830) : .white)
                                .frame(minWidth: 50, minHeight: Tokens.tapTarget)
                                .background { if on { Capsule().fill(.white.opacity(0.92)) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("From friends, \(SpellSubtitle.photoCount(story.friends.count))")
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .id(story.days.count)
                    }
                }
                .background(.white.opacity(0.1), in: Capsule())
                .padding(.horizontal, 20)
                .containerRelativeFrame(.horizontal, alignment: .center) { length, _ in
                    max(length, CGFloat(story.days.count + (story.friends.isEmpty ? 0 : 1)) * 50 + 40)
                }
            }
            .scrollIndicators(.hidden)
            .frame(minHeight: Tokens.tapTarget)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: selected, initial: true) {
                withAnimation(reduceMotion ? nil : Motion.snappy) { proxy.scrollTo(selected, anchor: .center) }
            }
        }
    }

    private func select(_ i: Int) {
        playing = false
        show(i)
    }

    private func show(_ i: Int) {
        guard selected != i else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { selected = i }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack {
            BackOrb()
            if let content, content.trips.count > 1 { tripArrows(content) }
            Spacer()
            if let days = content?.story.days, days.count > 1 {
                Button { playing.toggle() } label: {
                    Label(playing ? "Pause" : "Play the trip", systemImage: playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(GlassPillStyle())
            }
            Spacer()
            TimelineOrb {
                guard let date = chosenDate else { return }
                Haptics.tick()
                withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(on: date) }
            }
            .disabled(chosenDate == nil)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// The chosen day, or the day the first of the friends' photos was saved.
    private var chosenDate: Date? {
        guard let story = content?.story else { return nil }
        return story.days.indices.contains(selected) ? story.days[selected].date : story.friends.first?.localDate
    }

    /// Steps through the days, starting over from the first when the last one is showing.
    private func play() async {
        guard playing, let count = content?.story.days.count, count > 1 else { return }
        if selected >= count - 1 { show(0) }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, playing else { return }
            guard selected < count - 1 else { break }
            show(selected + 1)
        }
        playing = false
    }

    // MARK: Data

    private func open(_ id: UUID) {
        browsedTripID = id
        adding = false
        editing = nil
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
        let board = await Task.detached { TripBoard(story) }.value
        let updated = Content(trips: selection.saved, story: story, board: board)
        guard !Task.isCancelled else { return }
        let sameTrip = updated.story.trip.id == content?.story.trip.id
        withAnimation(reduceMotion || content == nil ? nil : Motion.fade) {
            content = updated
            let last = max(0, updated.story.days.count - (updated.story.friends.isEmpty ? 1 : 0))
            selected = sameTrip ? min(selected, last) : 0
            if !sameTrip { degrees = 8 }
        }
    }
}

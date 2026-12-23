import SwiftUI

/// Last trip's page: the pop-up map of one trip. Turn it, tap a day to raise its photo, or play the trip.
struct TripView: View {
    let initialTripID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var browsedTripID: String?
    @State private var content: Content?
    @State private var loaded = false
    @State private var selected = 0
    @State private var degrees = 8.0
    @State private var dragStart: Double?
    @State private var playing = false

    private nonisolated struct Content: Sendable {
        let trips: [Trip]
        let story: TripStory
        let board: TripBoard

        /// The trip next to this one in time, or nil at either end.
        func neighbor(older: Bool) -> Trip? {
            guard let i = trips.firstIndex(where: { $0.id == story.trip.id }) else { return nil }
            let next = older ? i + 1 : i - 1
            return trips.indices.contains(next) ? trips[next] : nil
        }
    }

    private nonisolated struct Request: Equatable, Sendable {
        let ready: Bool
        let revision: Int
        let removed: Set<String>
        let tripID: String?
    }

    var body: some View {
        let request = Request(ready: session.library.state == .ready, revision: session.library.revision,
                              removed: session.actions.removedIDs, tripID: browsedTripID ?? initialTripID)
        Group {
            if let content {
                if typeSize.isAccessibilitySize {
                    ScrollView { page(content, boardHeight: 300) }.scrollIndicators(.hidden)
                } else {
                    page(content, boardHeight: nil)
                }
            } else if loaded {
                ContentUnavailableView("No trip to show", systemImage: SpellLore.emblem(.lastTrip),
                                       description: Text("Trips appear when photos taken away from home have a location."))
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
        .task(id: request) { await rebuild(request) }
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
                .padding(.trailing, 100)
                .accessibilityAddTraits(.isHeader)
            Text("\(story.trip.label) · \(SpellSubtitle.photoCount(story.photoCount))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) { tripArrows(content) }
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

    private func tripArrow(_ symbol: String, to trip: Trip?, label: String) -> some View {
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
                          shown: standing(content.story), selected: selected, select: { select($0) })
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
    private func standing(_ story: TripStory) -> [Int] {
        Array(Set(Spells.thinned(Array(story.days.indices), max: 12) + [selected])).sorted()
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

    private func dayDetails(_ day: TripStory.Day, story: TripStory) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    dayTitle(day)
                    Spacer(minLength: 12)
                    daySubtitle(day)
                }
                VStack(alignment: .leading, spacing: 2) { dayTitle(day); daySubtitle(day) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(day.assets) { asset in
                        Button { router.openViewer(asset, in: story.assets) } label: { AssetTile(asset: asset, size: 82, radius: 12) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(asset.accessibilityLabel)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 82)
        }
        .frame(maxWidth: 640)
        .id(day.id)
        .transition(.opacity)
    }

    private func dayTitle(_ day: TripStory.Day) -> some View {
        Text(day.place ?? "Day \(day.number)").titleStyle(36).lineLimit(1)
    }

    private func daySubtitle(_ day: TripStory.Day) -> some View {
        Text("\(LocalClock.string(day.date, .weekdayDayMonth)) · \(SpellSubtitle.photoCount(day.assets.count))")
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular().lineLimit(1)
    }

    private func dayTabs(_ story: TripStory) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(story.days.enumerated()), id: \.element.id) { i, day in
                        Button { select(i) } label: {
                            Text(day.number, format: .number).font(.subheadline.weight(.heavy)).monospacedDigit()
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
                }
                .background(.white.opacity(0.1), in: Capsule())
                .padding(.horizontal, 20)
                .containerRelativeFrame(.horizontal, alignment: .center) { length, _ in
                    max(length, CGFloat(story.days.count) * 50 + 40)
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
            Spacer()
            if let days = content?.story.days, days.count > 1 {
                Button { playing.toggle() } label: {
                    Label(playing ? "Pause" : "Play the trip", systemImage: playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(GlassPillStyle())
            }
            Spacer()
            TimelineOrb {
                guard let days = content?.story.days, days.indices.contains(selected) else { return }
                Haptics.tick()
                withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(on: days[selected].date) }
            }
            .disabled(content == nil)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// Steps through the days, starting over from the first when the last one is showing.
    private func play() async {
        guard playing, let count = content?.story.days.count, count > 1 else { return }
        if selected == count - 1 { show(0) }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, playing else { return }
            guard selected < count - 1 else { break }
            show(selected + 1)
        }
        playing = false
    }

    // MARK: Data

    private func rebuild(_ request: Request) async {
        guard request.ready else { return session.library.ensureLoaded() }
        let trips = session.library.trips, assets = session.library.assets
        let today = SpellDeckView.today()
        let updated = await Task.detached(priority: .userInitiated) { () -> Content? in
            let visible = request.removed.isEmpty ? assets : assets.filter { !request.removed.contains($0.id) }
            let browsable = LastTrip.browsable(trips, assets: visible)
            guard let trip = browsable.first(where: { $0.id == request.tripID }) ?? LastTrip.pick(browsable, today: today),
                  let story = TripStory.build(trip, assets: visible, today: today) else { return nil }
            return Content(trips: browsable, story: story, board: TripBoard(story))
        }.value
        guard !Task.isCancelled else { return }
        let sameTrip = updated?.story.trip.id == content?.story.trip.id
        withAnimation(reduceMotion || content == nil ? nil : Motion.fade) {
            content = updated
            loaded = true
            let last = max(0, (updated?.story.days.count ?? 1) - 1)
            selected = sameTrip ? min(selected, last) : 0
            if !sameTrip { degrees = 8 }
        }
    }
}

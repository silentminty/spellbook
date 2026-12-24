import SwiftUI

/// Home as one dark table seen from above: today's pile of prints, the box of all photos and an object
/// for each spell. Spec: `docs/spells/home-table.md`.
///
/// This view gathers what lies on the table; `TableBoard` scrolls it. Scrolling only reaches the board
/// when another object wakes, so nothing here is worked out again while the table scrolls.
struct TableHomeView: View {
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    /// The time Daydream's photo is picked for. It moves on only while the day wheel asks.
    @State private var now = Date()

    var body: some View {
        let data = HomeData(session.timeline)
        let total = session.timeline.buckets.reduce(0) { $0 + $1.count }
        let bucketYears = session.timeline.buckets.lazy.filter { $0.count > 0 }.map(\.year)
        let years: ClosedRange<Int>? = bucketYears.min().flatMap { oldest in bucketYears.max().map { oldest...$0 } }
        let availability = deck.availability(session)
        // Spells wait for the library; the pile and the box only need the timeline.
        let spells = deck.data == nil ? [] : deck.arrangement.visible { availability[$0]?.isAvailable == true }
        let objects = Set([.today] + (total > 0 ? [.allPhotos] : []) + spells.map(TableObject.spell))
        // Years ago today shares the box's row: keep its room until the library answers, so the box doesn't move.
        let reserved: Set<TableObject> = deck.data == nil && !deck.arrangement.hidden.contains(.yearsAgoToday)
            ? [.spell(.yearsAgoToday)] : []
        let lead = data.lead.first
        // Until the library is there, the box holds what the newest months have.
        let covers = deck.data?.boxCovers ?? SpellTable.boxCovers(session.timeline.buckets.prefix(2).flatMap { $0.assets ?? [] })

        TableBoard(deck: deck, objects: objects, reserved: reserved, data: data, total: total, covers: covers,
                   subjects: TableSubjects(session: session, data: deck.data, years: years, now: now),
                   now: now, tick: tick)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: lead?.id, initial: true) {
                if let lead { session.ambient.focus(thumbhash: lead.thumbhash, key: "home-\(lead.id)") }
            }
            .onChange(of: scenePhase) { if scenePhase == .active { tick() } }
    }

    /// Only the minute is read from it, so the same minute changes nothing.
    private func tick() {
        let date = Date()
        if !Calendar.current.isDate(date, equalTo: now, toGranularity: .minute) { now = date }
    }
}

private struct TableBoard: View {
    let deck: SpellDeck
    let objects: Set<TableObject>
    let reserved: Set<TableObject>
    let data: HomeData
    let total: Int
    let covers: [Asset]
    let subjects: TableSubjects
    let now: Date
    let tick: () -> Void

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// The one object the light is on.
    @State private var awake = TableObject.today
    @State private var spinPicking = false
    @State private var scrolled = ScrollMemory()

    /// Kept outside SwiftUI's state: it changes on every frame and nothing is drawn from it.
    private final class ScrollMemory { var offset: CGFloat = 0 }

    /// The table's color at its far end and at its near end.
    private static let top = Color(hex: 0x20253A)
    private static let bottom = Color(hex: 0x1A1A2C)

    /// Home is on top, the app is active and nothing covers it.
    private var onTop: Bool {
        scenePhase == .active && !deck.arranging && router.section == .home
            && (router.paths[.home] ?? []).isEmpty && router.viewer == nil && !router.showSearch
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, viewport = geometry.size.height
            let layout = SpellTable.layout(objects, width: width, reserving: reserved)
            let height = layout.contentHeight(viewport: viewport)
            ScrollView {
                ZStack(alignment: .topLeading) {
                    surface(width: width, height: height)
                    light(layout)
                    ForEach(Array(layout.places.enumerated()), id: \.element.object) { index, place in
                        lying(place)
                            .accessibilitySortPriority(Double(-index))
                            .transition(.opacity)
                    }
                    name(layout, width: width)
                    HomeHeader(lead: data.lead.first, today: data.today, oneLine: true)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .frame(width: width)
                        .rise()
                        .accessibilitySortPriority(1)
                        .zIndex(3)
                    if deck.data != nil {
                        arrangeButton.position(x: width / 2, y: layout.height + 52)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .accessibilityElement(children: .contain)
                .animation(reduceMotion ? Motion.fade : Motion.spring, value: objects)
            }
            .scrollIndicators(.hidden)
            #if DEBUG
            .modifier(DebugTableScroll(ready: deck.data != nil))
            #endif
            .onScrollGeometryChange(for: TableObject?.self) { [scrolled] scroll in
                scrolled.offset = scroll.contentOffset.y + scroll.contentInsets.top
                return layout.awake(offset: scrolled.offset, viewport: viewport)
            } action: { _, object in
                if let object { awake = object }
            }
            // Objects can arrive, leave or move while the table stands still.
            .onChange(of: layout) {
                if let object = layout.awake(offset: scrolled.offset, viewport: viewport) { awake = object }
            }
        }
        // Past the table's ends (under the status bar, below the last row) it carries on in the same color.
        .background {
            VStack(spacing: 0) { Self.top; Self.bottom }.ignoresSafeArea()
        }
    }

    // MARK: The table

    /// The bare table. Touching and holding it opens "Arrange spells".
    private func surface(width: CGFloat, height: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: Self.top, location: 0), .init(color: Color(hex: 0x171C2E), location: 0.3),
                               .init(color: Color(hex: 0x131A2A), location: 0.6), .init(color: Self.bottom, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.5) { if deck.data != nil { deck.openArrange() } }
            .accessibilityHidden(true)
    }

    /// The warm light, on the awake object.
    @ViewBuilder private func light(_ layout: SpellTable.Layout) -> some View {
        if let place = layout.place(of: awake) {
            let radius = 380 * layout.scale
            Circle()
                .fill(RadialGradient(stops: [.init(color: Color(hex: 0xFFC484, opacity: 0.62), location: 0),
                                             .init(color: Color(hex: 0xEC8C6E, opacity: 0.26), location: 0.48),
                                             .init(color: Color(hex: 0x966EAA, opacity: 0), location: 1)],
                                     center: .center, startRadius: 0, endRadius: radius))
                .frame(width: radius * 2, height: radius * 2)
                .position(place.center)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: place.center)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// An object in its place: the awake one brighter and a little bigger.
    private func lying(_ place: SpellTable.Place) -> some View {
        let isAwake = awake == place.object
        return object(place, awake: isAwake)
            .frame(width: place.size.width, height: place.size.height)
            .rotationEffect(.degrees(place.tilt))
            .scaleEffect(isAwake ? 1.05 : 1)
            .colorMultiply(isAwake ? .white : Color(white: 0.74))
            .animation(reduceMotion ? Motion.fade : .easeInOut(duration: 0.35), value: isAwake)
            .position(place.center)
            .zIndex(isAwake ? 2 : 1)
    }

    @ViewBuilder private func object(_ place: SpellTable.Place, awake: Bool) -> some View {
        switch place.object {
        case .today:
            TablePile(assets: data.lead, emptyMessage: data.emptyMessage, size: place.size, awake: awake,
                      label: spoken(place.object)) { asset in
                router.openViewer(asset, in: session.timeline.loadedAssets, followsTimeline: true)
            }
        case .allPhotos:
            button(place.object) { router.go(.allPhotos) } label: {
                TableBox(covers: covers, size: place.size, awake: awake)
            }
        case .spell(let spell):
            spellObject(spell, size: place.size, lit: awake)
        }
    }

    @ViewBuilder private func spellObject(_ spell: SpellID, size: CGSize, lit: Bool) -> some View {
        let object = TableObject.spell(spell)
        let wake = TableWake(lit: lit, uncovered: onTop, reduceMotion: reduceMotion)
        let open = {
            if let data = deck.data { subjects.open(spell, data: data, router: router, spinPicking: spinPicking) }
        }
        if spell == .peopleOverTime {
            // Not a button: a tap on one of its faces opens that person.
            spoken(object, action: open) {
                TableStrip(people: subjects.people, size: size, wake: wake) { subjects.open(person: $0, router: router) }
            }
        } else {
            button(object, action: open) {
                switch spell {
                case .yearsAgoToday: TableCalendar(groups: subjects.yearsAgo, today: subjects.today, size: size, wake: wake)
                case .play: TableRadio(years: subjects.years, station: subjects.station, size: size, wake: wake)
                case .silver: TableLocket(size: size, wake: wake, onTop: onTop)
                case .passport: TableGlobe(size: size, wake: wake, onTop: onTop)
                case .colorOfYear: TableFan(palette: subjects.palette, size: size, wake: wake)
                case .livePortraits: TableFrame(portrait: subjects.portrait, size: size, wake: wake)
                case .spin:
                    TableProjector(color: subjects.spin?.color, size: size, wake: wake, onTop: onTop,
                                   picking: $spinPicking)
                case .lastTrip:
                    TableMap(story: subjects.trip?.story, scene: subjects.trip?.scene, size: size, wake: wake)
                case .impossibleDay:
                    TableWheel(photo: subjects.daydream, now: now, size: size, wake: wake, onTop: onTop, tick: tick)
                case .wideWorld: TableRing(photo: subjects.wideWorld?.photo, size: size, wake: wake)
                // Put away spells aren't on Home; the table only gets the ones above.
                case .peopleOverTime, .goldenHour, .whereItBegan: EmptyView()
                }
            }
        }
    }

    private func button(_ object: TableObject, action: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        spoken(object, action: action) {
            Button(action: action, label: label).buttonStyle(.plain)
        }
    }

    /// One object to VoiceOver: its name and line, and a button.
    private func spoken(_ object: TableObject, action: @escaping () -> Void,
                        @ViewBuilder content: () -> some View) -> some View {
        content()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(object))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }

    // MARK: Name and line

    private func title(_ object: TableObject) -> String {
        switch object {
        case .today: HomeHeader.title(for: data.lead.first?.localDate, today: data.today)
        case .allPhotos: "All photos"
        case .spell(let spell): spell.title
        }
    }

    /// The data line under the name.
    private func line(_ object: TableObject) -> String? {
        switch object {
        case .today:
            guard let lead = data.lead.first else { return nil }
            return [SpellSubtitle.photoCount(data.lead.count), lead.city].compactMap(\.self).joined(separator: " · ")
        case .allPhotos:
            return "\(total.formatted()) \(total == 1 ? "photo" : "photos")"
        case .spell(let spell):
            return subjects.line(spell)
        }
    }

    private func spoken(_ object: TableObject) -> String {
        [title(object), line(object)?.replacingOccurrences(of: " · ", with: ", ")].compactMap(\.self).joined(separator: ", ")
    }

    /// The awake object's name under it, on a soft dark patch so it reads over anything.
    @ViewBuilder private func name(_ layout: SpellTable.Layout, width: CGFloat) -> some View {
        ZStack {
            // An empty pile says "No photos yet" itself.
            if let place = layout.place(of: awake), !(awake == .today && data.lead.isEmpty) {
                let gap: CGFloat = awake == .today ? -4 : 8
                // Kept on the screen when the object is near an edge.
                let room = max(0, 2 * min(place.center.x, width - place.center.x) - 12)
                VStack(spacing: 0) {
                    Text(title(awake)).font(.system(size: 18, weight: .heavy)).tracking(-0.4)
                    if let line = line(awake) {
                        Text(line).font(.system(size: 13, weight: .semibold)).tabular()
                    }
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .background {
                    Ellipse()
                        .fill(EllipticalGradient(colors: [.black.opacity(0.55), .black.opacity(0.35), .clear]))
                        .padding(.horizontal, -14)
                        .padding(.vertical, -8)
                }
                .frame(width: room, height: 44, alignment: .top)
                .position(x: place.center.x, y: place.center.y + place.size.height / 2 + gap + 22)
                .id(awake)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.4), value: awake)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(2.5)
    }

    private var arrangeButton: some View {
        Button("Arrange") { deck.openArrange() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tokens.textSecondary)
            .padding(.horizontal, 20)
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
            .accessibilityHint("Opens a screen to hide spells or change the Home layout")
            .accessibilitySortPriority(-100)
    }
}

#if DEBUG
/// Simulator testing: `-debugTableScroll 900` scrolls the table that far once the spells are on it.
private struct DebugTableScroll: ViewModifier {
    let ready: Bool
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        let offset = UserDefaults.standard.double(forKey: "debugTableScroll")
        if offset > 0 {
            content
                .scrollPosition($position)
                .task(id: ready) {
                    guard ready else { return }
                    try? await Task.sleep(for: .seconds(2))
                    position.scrollTo(y: offset)
                }
        } else {
            content
        }
    }
}
#endif

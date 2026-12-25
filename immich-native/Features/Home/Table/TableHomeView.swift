import SwiftUI

/// Home as one dark table seen from above: today's pile of prints, the box of all photos and an object
/// for each spell. Spec: `docs/spells/home-table.md`.
///
/// This view gathers what lies on the table; `TableBoard` scrolls it. Scrolling only moves the lamp and the
/// brightness of the objects near it (`TableLamp`). It reaches the board when another object gets the light.
struct TableHomeView: View {
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    /// The time Daydream's photo is picked for. It moves on only while the pocket watch asks.
    @State private var now = Date()
    @State private var portrait = TablePortrait()

    var body: some View {
        let data = HomeData(session.timeline)
        let total = session.timeline.buckets.reduce(0) { $0 + $1.count }
        let bucketYears = session.timeline.buckets.lazy.filter { $0.count > 0 }.map(\.year)
        let years: ClosedRange<Int>? = bucketYears.min().flatMap { oldest in bucketYears.max().map { oldest...$0 } }
        let availability = deck.availability(session)
        // Spells wait for the library; the pile and the box only need the timeline.
        let spells = deck.data == nil ? [] : deck.arrangement.visible { availability[$0]?.isAvailable == true }
        let objects = Set([.today] + (total > 0 ? [.allPhotos] : []) + spells.map(TableObject.spell))
        let lead = data.lead.first
        // Until the library is there, the box holds what the newest months have.
        let covers = deck.data?.boxCovers ?? SpellTable.boxCovers(session.timeline.buckets.prefix(2).flatMap { $0.assets ?? [] })

        TableBoard(deck: deck, objects: objects, data: data, total: total, covers: covers,
                   subjects: TableSubjects(session: session, data: deck.data, years: years, now: now,
                                           portrait: deck.data.flatMap { portrait.today(in: $0.liveAssets, session: session) }),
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

/// Picking today's portrait sorts every Live Photo, so it is kept until something it depends on changes.
private final class TablePortrait {
    private struct Key: Equatable {
        let photos: [Asset]
        let removed: Set<String>
        let favorites: [String: Bool]
        /// Which day it is. Not the time of day, which would never be the same twice.
        let day: Int
    }

    private var last: (key: Key, portrait: Asset?)?

    func today(in photos: [Asset], session: Session) -> Asset? {
        let key = Key(photos: photos, removed: session.actions.removedIDs, favorites: session.actions.favoriteOverrides,
                      day: SpellBento.dayNumber(today: SpellDeckView.today()))
        let portrait = last?.key == key ? last?.portrait : LivePortraitsCard.todaysPortrait(in: photos, session: session)
        last = (key, portrait)
        return portrait
    }
}

private struct TableBoard: View {
    let deck: SpellDeck
    let objects: Set<TableObject>
    let data: HomeData
    let total: Int
    let covers: [Asset]
    let subjects: TableSubjects
    let now: Date
    let tick: () -> Void

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Compact on a phone on its side.
    @Environment(\.verticalSizeClass) private var verticalSize
    /// The sizes of the name and the line under it, which grow with the user's text size.
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 18
    @ScaledMetric(relativeTo: .footnote) private var lineSize: CGFloat = 13
    /// Where VoiceOver is put when editing starts, and when it ends or an object is hidden.
    @AccessibilityFocusState private var addFocused: Bool
    @AccessibilityFocusState private var focused: TableObject?
    /// The object that has the light, also while the table scrolls.
    @State private var lit = TableObject.today
    /// The object that is open. Nil while the table scrolls from one to the next.
    @State private var awake: TableObject? = .today
    /// The object whose name shows. It comes in after the object has opened.
    @State private var named: TableObject? = .today
    /// The object that is about to open, or whose name is about to come in.
    @State private var waking: (object: TableObject, task: Task<Void, Never>)?
    @State private var lamp = TableLamp()
    @State private var spinPicking = false
    @State private var scrolled = ScrollMemory()
    /// Where the user has put things.
    @State private var moves = TableMovesStore().load()
    /// The object in the hand.
    @State private var lifted: TableObject?
    @State private var drag = HomeDrag()
    @State private var probe = HomeProbe()
    /// The tray of spells that aren't on Home is open.
    @State private var adding = false

    /// The table's color at its far end and at its near end.
    private static let top = Color(hex: 0x20253A)
    private static let bottom = Color(hex: 0x1A1A2C)

    /// Home is the page in front.
    private var atHome: Bool {
        router.section == .home && (router.paths[.home] ?? []).isEmpty && router.viewer == nil && !router.showSearch
    }

    /// Home is on top, the app is active and nothing covers it.
    private var onTop: Bool { scenePhase == .active && atHome }

    /// Objects only move by themselves while nobody is putting things in order.
    private var moving: Bool { onTop && !deck.editing && lifted == nil }

    private var editing: Bool { deck.editing }

    /// How much the name under an object has grown with the text size. It stops growing at about twice.
    private var textGrowth: CGFloat { min(titleSize, 34) / 18 }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, viewport = geometry.size.height
            // On its side the screen is short: the table gets narrower, so the pile and its name fit.
            let limit = verticalSize == .compact
                ? SpellTable.width(fitting: viewport, nameRoom: 40 * textGrowth) : SpellTable.maxWidth
            let layout = SpellTable.layout(objects, width: width, limit: limit, moves: moves,
                                           nameRoom: 8 + 44 * textGrowth)
            let turns = layout.turns(viewport: viewport)
            let height = viewport + turns.range
            ScrollView {
                ZStack(alignment: .topLeading) {
                    surface(width: width, height: height)
                    TableLampLight(lamp: lamp, scale: layout.scale)
                    ForEach(Array(layout.places.enumerated()), id: \.element.object) { index, place in
                        lying(place, at: index, on: layout)
                            .accessibilitySortPriority(Double(-index))
                            .transition(.opacity.animation(Motion.fade))
                    }
                    if editing { minuses(layout) }
                    name(layout, width: width)
                    // Smaller on a short screen, so that the title stays above the pile.
                    HomeHeader(lead: data.lead.first, today: data.today, oneLine: true,
                               titleSize: verticalSize == .compact ? 40 : 60)
                        // Larger still, it would cover the pile; on a short screen there is no room to grow at all.
                        .dynamicTypeSize(...(verticalSize == .compact ? DynamicTypeSize.large : .accessibility1))
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        // Over the table, also when that is narrower than the screen.
                        .frame(width: min(width, max(SpellTable.designWidth, layout.scale * SpellTable.designWidth)))
                        .frame(width: width)
                        .rise()
                        // The edit bar takes its place.
                        .opacity(editing ? 0 : 1)
                        .allowsHitTesting(!editing)
                        .accessibilityHidden(editing)
                        .accessibilitySortPriority(1)
                        .zIndex(101)
                    if deck.data != nil, !editing {
                        editButton.position(x: width / 2, y: layout.editCenter)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .background(HomeProbeView(probe: probe))
                .gesture(hold(layout, width: width))
                .accessibilityElement(children: .contain)
                // Reduce Motion: nothing slides into a new place; what arrives and leaves still fades.
                .animation(reduceMotion ? nil : Motion.spring, value: objects)
            }
            .scrollIndicators(.hidden)
            #if DEBUG
            .modifier(DebugTableScroll(ready: deck.data != nil))
            #endif
            .scrollTargetBehavior(TableRest(turns: turns, scrolled: scrolled, locks: !editing && lifted == nil))
            .onScrollPhaseChange { [scrolled] _, phase in
                scrolled.scrolling = phase != .idle
                if phase == .interacting { scrolled.start = scrolled.offset }
                if phase == .idle || phase == .interacting { scrolled.landing = nil }
                if phase == .idle { settle(turns) }
            }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                scroll.contentOffset.y + scroll.contentInsets.top
            } action: { [scrolled] _, offset in
                scrolled.offset = offset
                scroll(turns)
            }
            // Objects can arrive, leave or move while the table stands still.
            .onChange(of: turns, initial: true) { relight(turns) }
            // Something was put down, maybe after the table scrolled along.
            .onChange(of: lifted) {
                guard lifted == nil else { return }
                relight(turns)
                loadPlaces()
            }
        }
        // Places that were moved on another device. While something is carried or edited they wait.
        .onChange(of: app.syncPreferences.spellRevision) { loadPlaces() }
        .ignoresSafeArea(.container, edges: .horizontal)
        .overlay(alignment: .top) { if editing { editControls } }
        .animation(reduceMotion ? nil : Motion.snappy, value: editing)
        .animation(reduceMotion ? nil : Motion.snappy, value: adding)
        // VoiceOver's two-finger scrub ends editing.
        .accessibilityAction(.escape) { endEditing() }
        .onChange(of: editing) {
            focusAfterEditing(editing)
            loadPlaces()
        }
        // Editing ends when Home is left or the app goes to the background.
        .onChange(of: atHome) { if !atHome { endEditing() } }
        .onChange(of: scenePhase) { if scenePhase == .background { endEditing() } }
        .onDisappear { endEditing() }
        // Past the table's ends (under the status bar, below the last row) it carries on in the same color.
        .background {
            VStack(spacing: 0) { Self.top; Self.bottom }.ignoresSafeArea()
        }
    }

    // MARK: The table

    /// The table moved under the lamp. The light waits while something is carried, so scrolling along changes
    /// nothing else.
    private func scroll(_ turns: SpellTable.Turns) {
        guard lifted == nil else { return }
        lamp.shine(turns, at: scrolled.offset)
        if let object = turns.object(at: scrolled.offset, keeping: lit), object != lit {
            if scrolled.scrolling, !editing { Haptics.tick() }
            lit = object
        }
        if let object = waking?.object ?? awake,
           object != lit || turns.light(on: object, at: scrolled.offset) < SpellTable.sleepsBelow { sleep() }
        // The last few points take the table a while, and by then it looks still.
        if let landing = scrolled.landing, abs(landing - scrolled.offset) < 4 { settle(turns) }
    }

    /// The table rests: whatever has the light wakes, first the object and then its name.
    private func settle(_ turns: SpellTable.Turns) {
        guard lifted == nil, let object = turns.object(at: scrolled.offset) else { return }
        lit = object
        guard waking?.object != object, awake != object || named != object else { return }
        if awake != object { sleep() }
        waking = (object, Task {
            if awake != object {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                awake = object
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            named = object
            waking = nil
        })
    }

    private func sleep() {
        waking?.task.cancel()
        waking = nil
        awake = nil
        named = nil
    }

    /// The table itself changed: the lamp goes to where it belongs now.
    private func relight(_ turns: SpellTable.Turns) {
        guard lifted == nil else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { lamp.shine(turns, at: scrolled.offset) }
        if !scrolled.scrolling { settle(turns) }
    }

    /// The bare table. While editing, a tap on it ends that.
    private func surface(width: CGFloat, height: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: Self.top, location: 0), .init(color: Color(hex: 0x171C2E), location: 0.3),
                               .init(color: Color(hex: 0x131A2A), location: 0.6), .init(color: Self.bottom, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { endEditing() }
            .accessibilityHidden(true)
    }

    /// An object in its place: brighter and a little bigger near the lamp, bigger still in the hand.
    /// While editing all are bright, with their edges showing, and rock.
    private func lying(_ place: SpellTable.Place, at index: Int, on layout: SpellTable.Layout) -> some View {
        let isAwake = awake == place.object
        let isLifted = lifted == place.object
        return object(place, awake: isAwake)
            .frame(width: place.size.width, height: place.size.height)
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(isLifted ? 0.5 : 0.24), lineWidth: 1)
                        .padding(-4)
                        .allowsHitTesting(false)
                }
            }
            .rotationEffect(.degrees(place.tilt))
            // Bigger things turn less, so their corners move about as far as small ones'.
            .modifier(HomeRocking(rocks: editing && !isLifted && !reduceMotion,
                                  degrees: min(2.4, 320 / max(1, Double(max(place.size.width, place.size.height)))), index: index))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isAwake)
            // Reduce Motion: the light changes, but nothing grows with it.
            .modifier(TableLit(level: lamp.level(of: place.object), bright: isLifted || editing, grows: !reduceMotion))
            .scaleEffect(isLifted ? 1.1 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLifted)
            .accessibilityActions { actions(place, on: layout) }
            .accessibilityFocused($focused, equals: place.object)
            .modifier(HomeCarried(drag: drag, lifted: isLifted))
            .position(place.center)
            // What was put down last is on top; the one in the hand is above everything on the table.
            .zIndex(isLifted ? 96 : Double(SpellTable.stackHeight(place, lit: lit)))
    }

    @ViewBuilder private func object(_ place: SpellTable.Place, awake: Bool) -> some View {
        switch place.object {
        case .today:
            TablePile(assets: data.lead, emptyMessage: data.emptyMessage, size: place.size, awake: awake,
                      label: spoken(place.object), resting: editing) { asset in
                open { router.openViewer(asset, in: session.timeline.loadedAssets, followsTimeline: true) }
            }
            .equatable()
        case .allPhotos:
            let show = {
                open {
                    Haptics.tap()
                    router.go(.allPhotos)
                }
            }
            button(place.object, action: show) {
                TableBox(covers: covers, size: place.size, awake: awake)
            }
        case .spell(let spell):
            spellObject(spell, size: place.size, lit: awake)
        }
    }

    @ViewBuilder private func spellObject(_ spell: SpellID, size: CGSize, lit: Bool) -> some View {
        let object = TableObject.spell(spell)
        let wake = TableWake(lit: lit, uncovered: moving, reduceMotion: reduceMotion)
        let show = {
            open { if let data = deck.data { subjects.open(spell, data: data, router: router, spinPicking: spinPicking) } }
        }
        if spell == .peopleOverTime {
            // Not a button: a tap on one of its faces opens that person.
            spoken(object, action: show) {
                TableStrip(people: subjects.people, size: size, wake: wake) { person in
                    open { subjects.open(person: person, router: router) }
                }
                .equatable()
            }
        } else {
            button(object, action: show) {
                switch spell {
                case .yearsAgoToday: TableCalendar(groups: subjects.yearsAgo, today: subjects.today, size: size, wake: wake)
                case .play: TableRadio(years: subjects.years, station: subjects.station, size: size, wake: wake)
                case .silver: TableLocket(size: size, wake: wake, onTop: moving)
                case .passport: TableGlobe(size: size, wake: wake, onTop: moving)
                case .colorOfYear: TableFan(palette: subjects.palette, size: size, wake: wake)
                case .livePortraits: TableFrame(portrait: subjects.portrait, size: size, wake: wake)
                case .spin:
                    TableProjector(slide: subjects.spin, size: size, wake: wake, onTop: moving,
                                   picking: $spinPicking)
                case .lastTrip:
                    TableMap(story: subjects.trip?.story, scene: subjects.trip?.scene, size: size, wake: wake)
                case .impossibleDay:
                    TableWatch(photo: subjects.daydream, now: now, size: size, wake: wake, onTop: moving, tick: tick)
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
            // Only the object's own rectangle takes a tap: the globe's map is much wider than the globe.
            Button(action: action) { label().contentShape(Rectangle()) }.buttonStyle(.plain)
        }
    }

    /// One object to VoiceOver: its name and line, and a button.
    private func spoken(_ object: TableObject, action: @escaping () -> Void,
                        @ViewBuilder content: () -> some View) -> some View {
        content()
            .accessibilityElement(children: .ignore)
            .contentShape(.accessibility, Rectangle())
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
            if let named, let place = layout.place(of: named), lifted == nil, !(named == .today && data.lead.isEmpty) {
                let gap: CGFloat = named == .today ? -4 : 8
                // Kept on the screen when the object is near an edge: it moves over rather than get too narrow.
                let fits = max(min(120, width - 12), min(width - 12, 2 * min(place.center.x, width - place.center.x) - 12))
                // Larger text needs more, wherever the object lies.
                let room = textGrowth > 1.01 ? max(fits, min(width - 12, 180 * textGrowth)) : fits
                let x = min(width - room / 2 - 6, max(room / 2 + 6, place.center.x))
                VStack(spacing: 0) {
                    Text(title(named)).font(.system(size: min(titleSize, 34), weight: .heavy)).tracking(-0.4)
                    if let line = line(named) {
                        Text(line).font(.system(size: min(lineSize, 26), weight: .semibold)).tabular()
                    }
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .background {
                    Ellipse()
                        .fill(EllipticalGradient(colors: [.black.opacity(0.55), .black.opacity(0.35), .clear]))
                        .padding(.horizontal, -14)
                        .padding(.vertical, -8)
                }
                .frame(width: room, height: 44 * textGrowth, alignment: .top)
                .position(x: x, y: place.center.y + place.size.height / 2 + gap + 22 * textGrowth)
                .id(named)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: named == nil ? 0.15 : 0.2), value: named)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(100)
    }

    private var editButton: some View {
        Button("Edit") { startEditing() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tokens.textSecondary)
            .padding(.horizontal, 20)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
            .accessibilityHint("Moves and hides spells, or changes the Home layout")
            .accessibilitySortPriority(-100)
    }

    // MARK: Picking things up

    private func hold(_ layout: SpellTable.Layout, width: CGFloat) -> HomeHoldGesture<TableTouch> {
        HomeHoldGesture(probe: probe, drag: drag) { point in
            let touch = SpellTable.touch(at: point, places: layout.places, lit: lit)
            // A minus that shows is a button, not a place to take hold.
            if editing, minusPlaces(layout).contains(where: { minus in
                hypot(minus.center.x - point.x, minus.center.y - point.y) <= SpellTable.touchTarget / 2
                    && !covered(touch, over: minus.height, on: layout)
            }) {
                return nil
            }
            // Not under the header, where the account button is, and nothing to edit before the spells are there.
            if touch == .bare, editing || deck.data == nil || point.y < SpellTable.movedTop * layout.scale { return nil }
            return touch
        } lift: { touched in
            // A hold on the bare table starts editing; there is nothing to drag.
            guard case .object(let object) = touched else {
                startEditing()
                return nil
            }
            drag.translation = .zero
            lifted = object
            Haptics.tap()
            guard let place = layout.place(of: object) else { return { _ in .zero } }
            return { translation in
                let center = SpellTable.clamp(CGPoint(x: place.center.x + translation.width, y: place.center.y + translation.height),
                                              size: place.size, in: layout.bounds)
                return CGSize(width: center.x - place.center.x, height: center.y - place.center.y)
            }
        } drop: { touched, translation in
            if case .object(let object) = touched { put(object, down: translation, on: layout) }
        }
    }

    private func put(_ object: TableObject, down translation: CGSize, on layout: SpellTable.Layout) {
        // All at once: the object's place takes over from the drag without a jump.
        lifted = nil
        drag.translation = .zero
        guard let place = layout.place(of: object) else { return }
        // Picked up and put straight back: it only goes on top, and only if it had been moved before.
        if hypot(translation.width, translation.height) < 3 {
            if let offset = moves.offset(of: object) { save(moves.putting(object, at: offset)) }
        } else {
            move(place, by: translation, on: layout)
        }
    }

    /// Puts an object `translation` from where it lies now, and on top.
    private func move(_ place: SpellTable.Place, by translation: CGSize, on layout: SpellTable.Layout) {
        let center = SpellTable.clamp(CGPoint(x: place.center.x + translation.width, y: place.center.y + translation.height),
                                      size: place.size, in: layout.bounds)
        save(moves.putting(place.object, at: CGSize(width: (center.x - place.home.x) / layout.scale,
                                                    height: (center.y - place.home.y) / layout.scale)))
    }

    private func save(_ moved: TableMoves) {
        moves = moved
        TableMovesStore().save(moved)
        session.sync?.changed()
    }

    /// Shows the saved places, which syncing may have changed.
    private func loadPlaces() {
        guard !editing, lifted == nil else { return }
        let saved = TableMovesStore().load()
        guard saved != moves else { return }
        withAnimation(reduceMotion ? nil : Motion.spring) { moves = saved }
    }

    // MARK: Editing

    private func startEditing() {
        guard !deck.editing, deck.data != nil else { return }
        Haptics.tap()
        deck.editing = true
    }

    private func endEditing() {
        adding = false
        deck.editing = false
    }

    /// VoiceOver lands on the edit bar when editing starts, and back on the object with the light when it ends.
    private func focusAfterEditing(_ started: Bool) {
        Task {
            // Once the bar, or the table without it, is there.
            try? await Task.sleep(for: .milliseconds(500))
            guard deck.editing == started, atHome else { return }
            if started { addFocused = true } else { focused = lit }
        }
    }

    /// Opening a page: not while editing.
    private func open(_ page: () -> Void) {
        if !editing, lifted == nil { page() }
    }

    private var editControls: some View {
        VStack(spacing: 10) {
            HomeEditBar(layouts: SpellLayoutStyle.available(isPhone: UIDevice.current.userInterfaceIdiom == .phone),
                        layout: .table, canTidy: objects.contains { moves.rank(of: $0) != nil }, adding: adding,
                        addFocused: $addFocused) {
                adding.toggle()
            } onLayout: { layout in
                Haptics.tick()
                endEditing()
                deck.setLayout(layout)
                session.sync?.changed()
            } onTidy: {
                Haptics.tick()
                withAnimation(reduceMotion ? nil : Motion.spring) { save(moves.tidied()) }
            } onDone: {
                endEditing()
            }
            if adding {
                SpellTray(items: deck.arrangement.tray(availability: deck.availability(session))) { spell in
                    Haptics.tick()
                    deck.putBack(spell)
                    session.sync?.changed()
                }
                .transition(.opacity.animation(Motion.fade))
            }
        }
        // As large as the accessibility sizes go before the bar and the tray would cover the table.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: 440)
        .transition(reduceMotion ? .opacity.animation(Motion.fade) : .opacity.combined(with: .offset(y: -12)))
    }

    private func hide(_ spell: SpellID, on layout: SpellTable.Layout) {
        // VoiceOver goes on to the object that was next to it.
        let index = layout.places.firstIndex { $0.object == .spell(spell) } ?? 0
        let left = layout.places.map(\.object).filter { $0 != .spell(spell) }
        let neighbor = left.isEmpty ? nil : left[min(index, left.count - 1)]
        Haptics.tick()
        deck.hide(spell)
        session.sync?.changed()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            focused = neighbor
        }
    }

    /// Whether what is touched lies above something at `height`.
    private func covered(_ touch: TableTouch, over height: Double, on layout: SpellTable.Layout) -> Bool {
        guard case .object(let object) = touch, let place = layout.place(of: object) else { return false }
        return Double(SpellTable.stackHeight(place, lit: lit)) > height
    }

    /// Where each minus goes, and how high it lies: just above its object, so what is put on top of the
    /// object covers its minus too.
    private func minusPlaces(_ layout: SpellTable.Layout) -> [(spell: SpellID, center: CGPoint, index: Int, height: Double)] {
        let table = CGRect(x: layout.bounds.minX, y: 0, width: layout.bounds.width, height: layout.bounds.maxY)
        return layout.places.enumerated().compactMap { index, place in
            guard case .spell(let spell) = place.object, place.object != lifted else { return nil }
            return (spell, SpellTable.minusCenter(place, in: table), index,
                    Double(SpellTable.stackHeight(place, lit: lit)) + 0.5)
        }
    }

    /// The glass minus at each spell object's corner. Today and All photos always stay.
    private func minuses(_ layout: SpellTable.Layout) -> some View {
        ForEach(minusPlaces(layout), id: \.spell) { minus in
            Button { hide(minus.spell, on: layout) } label: {
                Image(systemName: "minus")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .liquidGlass(in: Circle())
                    .frame(width: SpellTable.touchTarget, height: SpellTable.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide \(minus.spell.title)")
            .accessibilitySortPriority(Double(-minus.index) - 0.5)
            .position(minus.center)
            .zIndex(minus.height)
            .transition(.opacity)
        }
    }

    /// What VoiceOver can do with an object besides opening it.
    @ViewBuilder private func actions(_ place: SpellTable.Place, on layout: SpellTable.Layout) -> some View {
        let step = 24 * layout.scale
        Button("Move up") { move(place, by: CGSize(width: 0, height: -step), on: layout) }
        Button("Move down") { move(place, by: CGSize(width: 0, height: step), on: layout) }
        Button("Move left") { move(place, by: CGSize(width: -step, height: 0), on: layout) }
        Button("Move right") { move(place, by: CGSize(width: step, height: 0), on: layout) }
        if case .spell(let spell) = place.object {
            Button("Hide from Home") { hide(spell, on: layout) }
        }
    }
}

/// Kept outside SwiftUI's state: it changes on every frame and nothing is drawn from it.
private final class ScrollMemory {
    var offset: CGFloat = 0
    /// A finger scrolls the table, or it still moves from that.
    var scrolling = false
    /// Where the finger took the table.
    var start: CGFloat = 0
    /// Where the table will rest, from letting go until it lies still.
    var landing: CGFloat?
}

/// Lets go of the table with one object under the lamp (`SpellTable.Turns.rest`).
private struct TableRest: ScrollTargetBehavior {
    let turns: SpellTable.Turns
    let scrolled: ScrollMemory
    /// False while something is carried or the table is edited: then it scrolls freely.
    let locks: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard locks else { return }
        guard scrolled.scrolling else {
            // The table or the screen changed, as when the phone is turned: something stays under the lamp.
            target.rect.origin.y = turns.rest(from: target.rect.minY, letGoAt: target.rect.minY, velocity: 0)
            target.anchor = .top
            return
        }
        let offset = turns.rest(from: scrolled.start, letGoAt: scrolled.offset, velocity: context.velocity.dy)
        target.rect.origin.y = offset
        target.anchor = .top
        scrolled.landing = offset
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

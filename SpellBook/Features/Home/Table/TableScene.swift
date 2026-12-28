import SwiftUI

/// The things on either table, their controls and the hand that can move them.
struct TableScene: View {
    let pad: PadTable?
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
    @State private var light = TableLight()
    /// Drag and hover bookkeeping never participate in observation.
    @State private var pointer = PadLamp()
    @FocusState private var keyFocus: TableObject?
    private var lamp: TableLamp { light.lamp }
    /// On a stationary table, only waking changes which object rises above its neighbors.
    private var lit: TableObject { pad == nil ? light.lit : light.awake ?? .today }
    private var awake: TableObject? { pad != nil && !moving ? nil : light.awake }
    @State private var spinPicking = false
    /// Where the user has put things.
    @State private var saved: (board: TableMovesStore.Board, moves: TableMoves)?
    private var board: TableMovesStore.Board { pad?.board ?? (deck.isPad ? .narrow : .phone) }
    private var moves: TableMoves {
        if let saved, saved.board == board { return saved.moves }
        return TableMovesStore(board: board).load()
    }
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
    private var moving: Bool {
        onTop && !deck.editing && lifted == nil && (pad == nil || router.selectedAssetForInspector == nil)
    }

    private var editing: Bool { deck.editing }

    /// How much the name under an object has grown with the text size. It stops growing at about twice.
    private var textGrowth: CGFloat { min(titleSize, 34) / 18 }

    var body: some View {
        Group {
            if let pad {
                let layout = pad.layout(objects, moves: moves)
                PadTableBoard(
                    pad: pad, layout: layout, light: light, pointer: pointer, active: moving, probe: probe,
                    ready: deck.data != nil
                ) {
                    sheet(layout, size: pad.size)
                }
                .onChange(of: layout, initial: true) {
                    router.hole.show(probe) { [layout] object in
                        layout.place(of: object).map { PadHoleShape.over($0, scale: layout.scale) }
                    }
                }
                .overlay(alignment: .top) { padHeader(pad) }
                .accessibilityElement(children: .contain)
            } else {
                TableBoard(
                    objects: objects, moves: moves, textGrowth: textGrowth, editing: editing, lifted: lifted,
                    ready: deck.data != nil, light: light, loadPlaces: loadPlaces
                ) { layout, size in
                    sheet(layout, size: size)
                }
            }
        }
        .onChange(of: focused) { followFocus(focused) }
        .onChange(of: keyFocus) { followFocus(keyFocus) }
        .onChange(of: board, initial: true) {
            if lifted != nil {
                lifted = nil
                drag.translation = .zero
            }
            loadPlaces()
        }
        .overlay(alignment: pad == nil ? HomeEditControls<EmptyView, EmptyView>.alignment : .bottom) {
            if editing { editControls.padding(.bottom, pad.map { $0.size.height - $0.safe.maxY } ?? 0) }
        }
        .animation(reduceMotion ? nil : Motion.snappy, value: editing)
        .animation(reduceMotion ? nil : Motion.snappy, value: adding)
        // VoiceOver's two-finger scrub ends editing.
        .accessibilityAction(.escape) { endEditing() }
        .onChange(of: editing) {
            router.arrangingHome = editing
            focusAfterEditing(editing)
            loadPlaces()
        }
        // Editing ends when Home is left or the app goes to the background.
        .onChange(of: atHome) { if !atHome { endEditing() } }
        .onChange(of: scenePhase) { if scenePhase == .background { endEditing() } }
        .onDisappear {
            endEditing()
            router.arrangingHome = false
        }
        // Past the table's ends (under the status bar, below the last row) it carries on in the same color.
        .background {
            VStack(spacing: 0) {
                Self.top; Self.bottom
            }.ignoresSafeArea()
        }
    }

    // MARK: The table

    private func sheet(_ layout: SpellTable.Layout, size: CGSize) -> some View {
        let width = size.width, height = size.height
        return ZStack(alignment: .topLeading) {
            surface(width: width, height: height)
            TableLampLight(lamp: lamp, scale: layout.scale, stationary: pad != nil)
            ForEach(Array(layout.places.enumerated()), id: \.element.object) { index, place in
                lying(place, at: index, on: layout)
                    .accessibilitySortPriority(Double(-index))
                    .transition(.opacity.animation(Motion.fade))
            }
            if editing { minuses(layout) }
            TableName(
                layout: layout, pad: pad, light: light, width: width,
                hidden: lifted != nil || (pad != nil && !moving), empty: data.lead.isEmpty,
                titleSize: titleSize, lineSize: lineSize, title: title, line: line)
            if pad == nil {
                // Smaller on a short screen, so that the title stays above the pile.
                HomeHeader(
                    lead: data.lead.first, today: data.today, oneLine: true,
                    titleSize: verticalSize == .compact ? 40 : 60
                )
                // Larger still, it would cover the pile; on a short screen there is no room to grow at all.
                .dynamicTypeSize(...(verticalSize == .compact ? DynamicTypeSize.large : .accessibility1))
                .padding(.horizontal, 20)
                .padding(.top, 8)
                // Over the table, also when that is narrower than the screen.
                .frame(width: min(width, max(SpellTable.designWidth, layout.scale * SpellTable.designWidth)))
                .frame(width: width)
                .rise()
                .allowsHitTesting(!editing)
                .accessibilityHidden(editing)
                .accessibilitySortPriority(1)
                .zIndex(101)
                if deck.data != nil, !editing {
                    editButton.position(x: width / 2, y: layout.editCenter)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(HomeProbeView(probe: probe))
        .gesture(hold(layout))
        .modifier(TableReadingOrder(scrolling: pad == nil))
        // Reduce Motion: nothing slides into a new place; what arrives and leaves still fades.
        .animation(reduceMotion ? nil : Motion.spring, value: objects)
    }

    private func followFocus(_ object: TableObject?) {
        guard let pad, let object, moving else { return }
        PadWelcome.shared.end(.key)
        pointer.rest(on: object, layout: pad.layout(objects, moves: moves), light: light, reduceMotion: reduceMotion)
    }

    private func padHeader(_ pad: PadTable) -> some View {
        let showEdit: (() -> Void)? = deck.data == nil ? nil : { startEditing() }
        let limit: CGFloat = max(1, pad.titleWidth - 40)
        return HomeHeader(
            lead: data.lead.first, today: data.today, oneLine: true, titleSize: 60,
            titleWidth: limit, editTable: showEdit
        )
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.top, pad.safe.minY)
        .padding(.leading, pad.safe.minX)
        .padding(.trailing, pad.size.width - pad.safe.maxX)
        .allowsHitTesting(!editing)
        .accessibilityHidden(editing)
    }

    /// The bare table. While editing, a tap on it ends that.
    private func surface(width: CGFloat, height: CGFloat) -> some View {
        LinearGradient(
            stops: [
                .init(color: Self.top, location: 0), .init(color: Color(hex: 0x171C2E), location: 0.3),
                .init(color: Color(hex: 0x131A2A), location: 0.6), .init(color: Self.bottom, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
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
            .environment(\.stationaryTable, pad != nil)
            .modifier(TableHitArea(enabled: pad != nil))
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
            .modifier(
                HomeRocking(
                    rocks: editing && (pad == nil || onTop) && !isLifted && !reduceMotion,
                    degrees: min(2.4, 320 / max(1, Double(max(place.size.width, place.size.height)))), index: index)
            )
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isAwake)
            // Reduce Motion: the light changes, but nothing grows with it.
            .modifier(TableLit(level: lamp.level(of: place.object), bright: isLifted || editing, grows: !reduceMotion))
            .scaleEffect(isLifted ? 1.1 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLifted)
            .accessibilityActions { actions(place, on: layout) }
            .accessibilityFocused($focused, equals: place.object)
            .modifier(TableFocus(object: place.object, enabled: pad != nil, focus: $keyFocus))
            .modifier(HomeCarried(drag: drag, lifted: isLifted))
            .position(place.center)
            // What was put down last is on top; the one in the hand is above everything on the table.
            .zIndex(isLifted ? 96 : Double(SpellTable.stackHeight(place, lit: lit)))
    }

    @ViewBuilder private func object(_ place: SpellTable.Place, awake: Bool) -> some View {
        switch place.object {
        case .today:
            TablePile(
                assets: data.lead, emptyMessage: data.emptyMessage, size: place.size, awake: awake,
                label: spoken(place.object), resting: editing
            ) { asset in
                open(place.object) { router.openViewer(asset, in: session.timeline) }
            }
            .equatable()
        case .allPhotos:
            let show = {
                open(place.object) {
                    Haptics.tap()
                    router.push(.allPhotos)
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
            open(object) {
                if let data = deck.data { subjects.open(spell, data: data, router: router, spinPicking: spinPicking) }
            }
        }
        if spell == .peopleOverTime {
            // Not a button: a tap on one of its faces opens that person.
            spoken(object, action: show) {
                TableStrip(people: subjects.people, size: size, wake: wake) { person in
                    open(object) { subjects.open(person: person, router: router) }
                }
                .equatable()
            }
        } else {
            button(object, action: show) {
                switch spell {
                case .yearsAgoToday:
                    TableCalendar(groups: subjects.yearsAgo, today: subjects.today, size: size, wake: wake)
                case .play: TableRadio(years: subjects.years, station: subjects.station, size: size, wake: wake)
                case .silver: TableLocket(size: size, wake: wake, onTop: moving)
                case .passport: TableGlobe(size: size, wake: wake, onTop: moving)
                case .colorOfYear: TableFan(palette: subjects.palette, size: size, wake: wake)
                case .livePortraits: TableFrame(portrait: subjects.portrait, size: size, wake: wake)
                case .spin:
                    TableProjector(
                        slide: subjects.spin, size: size, wake: wake, onTop: moving,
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

    private func button(
        _ object: TableObject, action: @escaping () -> Void,
        @ViewBuilder label: () -> some View
    ) -> some View {
        spoken(object, action: action) {
            // Only the object's own rectangle takes a tap: the globe's map is much wider than the globe.
            Button(action: action) {
                label().modifier(TableHitArea(enabled: pad != nil)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// One object to VoiceOver: its name and line, and a button.
    private func spoken(
        _ object: TableObject, action: @escaping () -> Void,
        @ViewBuilder content: () -> some View
    ) -> some View {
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
        [title(object), line(object)?.replacingOccurrences(of: " · ", with: ", ")].compactMap(\.self).joined(
            separator: ", ")
    }

    private var editButton: some View { TableEditButton(start: startEditing) }

    // MARK: Picking things up

    private func hold(_ layout: SpellTable.Layout) -> HomeHoldGesture<TableTouch> {
        HomeHoldGesture(probe: probe, drag: drag, scrolls: pad == nil, bottomCover: { deck.editBarHeight }) { point in
            let touch = SpellTable.touch(at: point, places: layout.places, lit: lit)
            // A minus that shows is a button, not a place to take hold.
            if editing,
                minusPlaces(layout).contains(where: { minus in
                    hypot(minus.center.x - point.x, minus.center.y - point.y) <= SpellTable.touchTarget / 2
                        && !covered(touch, over: minus.height, on: layout)
                })
            {
                return nil
            }
            // Not under the header, where the account button is, and nothing to edit before the spells are there.
            if touch == .bare, editing || deck.data == nil || pad == nil && point.y < SpellTable.movedTop * layout.scale
            {
                return nil
            }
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
                let center = SpellTable.clamp(
                    CGPoint(x: place.center.x + translation.width, y: place.center.y + translation.height),
                    size: layout.footprint(place), in: layout.bounds)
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
        save(layout.moving(place, by: translation, in: moves))
    }

    private func save(_ moved: TableMoves) {
        saved = (board, moved)
        TableMovesStore(board: board).save(moved)
        if board == .phone { session.sync?.changed() }
    }

    /// Shows the saved places, which syncing may have changed.
    private func loadPlaces() {
        guard !editing, lifted == nil else { return }
        let saved = TableMovesStore(board: board).load()
        guard self.saved?.board != board || saved != moves else { return }
        withAnimation(reduceMotion || self.saved?.board != board ? nil : Motion.spring) {
            self.saved = (board, saved)
        }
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

    /// Opening a page: not while editing. On iPad it opens out of its object; the pile's Viewer doesn't.
    private func open(_ object: TableObject, _ page: () -> Void) {
        guard !editing, lifted == nil else { return }
        followFocus(object)
        if pad != nil, object != .today {
            router.hole.open(object, push: page)
        } else {
            page()
        }
    }

    private var editControls: some View {
        HomeEditControls(
            deck: deck, adding: adding, bottom: pad != nil || HomeEditControls<EmptyView, EmptyView>.atBottom
        ) {
            HomeEditBar(
                layouts: SpellLayoutStyle.allCases,
                layout: .table, canTidy: objects.contains { moves.rank(of: $0) != nil }, adding: adding,
                addFocused: $addFocused
            ) {
                adding.toggle()
            } onLayout: { layout in
                Haptics.tick()
                endEditing()
                deck.setLayout(layout, session: session)
            } onTidy: {
                Haptics.tick()
                withAnimation(reduceMotion ? nil : Motion.spring) { save(moves.tidied()) }
            } onDone: {
                endEditing()
            }
        } tray: {
            SpellTray(items: deck.arrangement.tray(availability: deck.availability(session))) { spell in
                Haptics.tick()
                deck.putBack(spell)
                session.sync?.changed()
            }
        }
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
    private func minusPlaces(_ layout: SpellTable.Layout) -> [(
        spell: SpellID, center: CGPoint, index: Int, height: Double
    )] {
        let table =
            pad?.safe ?? CGRect(x: layout.bounds.minX, y: 0, width: layout.bounds.width, height: layout.bounds.maxY)
        return layout.places.enumerated().compactMap { index, place in
            guard case .spell(let spell) = place.object, place.object != lifted else { return nil }
            return (
                spell, SpellTable.minusCenter(place, in: table), index,
                Double(SpellTable.stackHeight(place, lit: lit)) + 0.5
            )
        }
    }

    /// The glass minus at each spell object's corner. Today and All photos always stay.
    private func minuses(_ layout: SpellTable.Layout) -> some View {
        ForEach(minusPlaces(layout), id: \.spell) { minus in
            Button {
                hide(minus.spell, on: layout)
            } label: {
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
        let step = 24 * (pad == nil ? layout.scale : 1)
        Button("Move up") { move(place, by: CGSize(width: 0, height: -step), on: layout) }
        Button("Move down") { move(place, by: CGSize(width: 0, height: step), on: layout) }
        Button("Move left") { move(place, by: CGSize(width: -step, height: 0), on: layout) }
        Button("Move right") { move(place, by: CGSize(width: step, height: 0), on: layout) }
        if case .spell(let spell) = place.object {
            Button("Hide from Home") { hide(spell, on: layout) }
        }
    }
}

/// Buttons take keyboard focus themselves. The pile and the strip also need a stop.
private struct TableFocus: ViewModifier {
    let object: TableObject
    let enabled: Bool
    let focus: FocusState<TableObject?>.Binding

    func body(content: Content) -> some View {
        if enabled {
            if object == .today || object == .spell(.peopleOverTime) {
                content.focusable().focused(focus, equals: object)
            } else {
                content.focused(focus, equals: object)
            }
        } else {
            content
        }
    }
}

/// Keep a scaled-down object reachable at the smallest window sizes.
private struct TableHitArea: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        } else {
            content
        }
    }
}

/// The phone groups the header with its scrolling rows. On iPad the header, Edit and the
/// stationary objects must share one set of VoiceOver priorities.
private struct TableReadingOrder: ViewModifier {
    let scrolling: Bool
    func body(content: Content) -> some View {
        if scrolling { content.accessibilityElement(children: .contain) } else { content }
    }
}

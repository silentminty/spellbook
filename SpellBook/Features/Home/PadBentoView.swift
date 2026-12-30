import SwiftUI

private enum BentoItem: Hashable {
    case day(Date)
    case tile(TableObject)
}

/// The scrolling iPad Bento. The photos above the spells need only the newest timeline buckets.
struct PadBentoView: View {
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var pickedDay: Date?
    @State private var viewedID: String?
    /// The tile under the pointer, and the one with keyboard focus.
    @State private var hovered: BentoItem?
    @FocusState private var focused: BentoItem?
    /// This iPad's order: every spell, hidden ones too.
    @State private var order = PadBentoOrderStore().load()
    @State private var drag = HomeDrag()
    @State private var probe = HomeProbe()
    /// Says where the All photos button is, which isn't one of the grid's tiles.
    @State private var allPhotosProbe = HomeProbe()
    @State private var fanClip = HomeProbe()
    @State private var lift: HomeLift<TableObject>?
    /// The tile picked up last lies above the others, also while it settles.
    @State private var topmost: TableObject?

    /// From the window's safe top to the header.
    private static let headerTop: CGFloat = 8
    /// The height of the header's buttons.
    private static let buttonHeight: CGFloat = 52

    /// A tile in its spot.
    private struct Place: Identifiable {
        let spell: SpellID
        var object: TableObject { .spell(spell) }
        let style: SpellTileSize
        let frame: CGRect
        /// Its spot's number, from 0, which is also where VoiceOver reads it.
        let index: Int
        var id: TableObject { object }
    }

    private var editing: Bool { deck.editing }

    var body: some View {
        let data = HomeData(session.timeline, maxDays: 6)
        let shown = data.items(on: pickedDay)
        let shownDay = shown.first.map { LocalClock.startOfDay($0.localDate) }
        GeometryReader { window in
            let area = window.size
            let insets = window.safeAreaInsets
            let size = CGSize(
                width: area.width + insets.leading + insets.trailing,
                height: area.height + insets.top + insets.bottom)
            let photos = PadBento.Photos(window: size, safeWidth: area.width, dayCount: data.week.count)
            ScrollView {
                VStack(spacing: PadBento.gap) {
                    header(data, lead: shown.first, canReturn: shownDay != nil && shownDay != data.leadDay)
                        .padding(.top, Self.headerTop)
                        .padding(.horizontal, PadBento.margin)
                        // The fan's tilted cards reach up here; the buttons stay in front of them.
                        .zIndex(1)
                    photosSection(photos, data: data, shown: shown, selected: shownDay)
                        .disabled(editing)
                        .motionRests(editing)
                        .allowsHitTesting(!editing)
                        .accessibilityHidden(editing)
                    if let library = deck.data {
                        spells(library, board: PadBento.Board(window: size), width: area.width)
                    }
                }
                .padding(.bottom, PadBento.margin)
                .frame(minHeight: area.height, alignment: .top)
                .background { SpellEditEnd(deck: deck) }
            }
            .scrollIndicators(.hidden)
        }
        .background(AmbientBackground())
        // After the background, which rests with the rest while Home scrolls.
        .modifier(HomeScrollActivity())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(
            SpellEditChrome(deck: deck, canTidy: order != PadBento.firstOrder) {
                reorder(PadBento.firstOrder)
            } putBack: { spell in
                // To the place it had in this iPad's order.
                deck.unhide(spell)
            }
        )
        .onChange(of: deck.data == nil, initial: true) {
            if deck.data == nil { router.hole.show(allPhotosProbe, holeOver: holes([:])) }
        }
        .onChange(of: editing) {
            if !editing { topmost = nil }
        }
        .onChange(of: shown.first?.id, initial: true) {
            if let a = shown.first { session.ambient.focus(thumbhash: a.thumbhash, key: "home-\(a.id)") }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { pickedDay = nil }
        }
    }

    // MARK: Header

    private func header(_ data: HomeData, lead: Asset?, canReturn: Bool) -> some View {
        HStack(spacing: 12) {
            HomeDayTitle(lead: lead, today: data.today, oneLine: true)
                .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            if canReturn {
                Button {
                    withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = nil }
                } label: {
                    Text(data.returnLabel)
                        .font(.headline)
                        .fixedSize()
                        .padding(.horizontal, 18)
                        .frame(minHeight: Self.buttonHeight)
                        .barGlass(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
            }
            Button {
                router.open(outOf: .allPhotos) {
                    Haptics.tap()
                    router.push(.allPhotos)
                }
            } label: {
                Text("All photos")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .fixedSize()
                    .padding(.horizontal, 22)
                    .frame(minHeight: Self.buttonHeight)
                    .barGlass(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background(HomeProbeView(probe: allPhotosProbe))
            .hoverEffect(.highlight)
            SearchOrb(size: Self.buttonHeight) { router.openSearch() }
            AccountMenu(size: Self.buttonHeight)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(1)
        .rise()
        // While the spells are arranged, the edit bar takes the header's place.
        .opacity(editing ? 0 : 1)
        .allowsHitTesting(!editing)
        .accessibilityHidden(editing)
    }

    // MARK: Photos

    private func photosSection(_ photos: PadBento.Photos, data: HomeData, shown: [Asset], selected: Date?) -> some View
    {
        ZStack(alignment: .topLeading) {
            HomeFan(
                shown: shown, emptyMessage: data.emptyMessage, maxCardWidth: 1, viewedID: $viewedID, bentoClip: fanClip
            )
            .frame(width: photos.fan.width, height: photos.fan.height)
            // Leave room for the tilted cards in the margin, but keep the last 12 points before the days clear.
            .padding(.horizontal, PadBento.margin)
            .padding(.vertical, 28)
            .clipped()
            .background(HomeProbeView(probe: fanClip))
            .contentShape(Rectangle())
            .padding(.vertical, -28)
            .accessibilitySortPriority(1)
            if let days = photos.days {
                PadBentoDays(
                    data: data, selected: selected, columns: photos.columns, hovered: $hovered, focused: $focused
                ) { day in
                    session.pipeline.prefetch(data.items(on: day).prefix(4).map(\.id), .preview)
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = day }
                }
                .frame(width: days.width, height: days.height)
                .offset(x: days.minX, y: days.minY)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: photos.height, alignment: .top)
        .accessibilityElement(children: .contain)
    }

    // MARK: Spells

    private func spells(_ library: SpellDeckData, board: PadBento.Board, width: CGFloat) -> some View {
        let availability = deck.availability(session)
        let visible = deck.arrangement.visible { availability[$0]?.isAvailable == true }
        let tiles = PadBento.tiles(visible, in: order)
        let spots = PadBento.spots(count: tiles.count, on: board)
        let grid = PadBento.grid(spots, on: board, width: width)
        let places = tiles.enumerated().compactMap { index, object -> Place? in
            guard case .spell(let spell) = object else { return nil }
            return Place(spell: spell, style: spots[index].style, frame: grid.frames[index], index: index)
        }
        let frames = Dictionary(uniqueKeysWithValues: places.map { ($0.object, $0.frame) })

        return LazyVStack(spacing: PadBento.gap) {
            Text("Spells").sectionTitleStyle()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PadBento.margin)
            PadBentoPlaces(height: grid.height, lift: lift) {
                ForEach(places) { place in
                    tile(place, library: library, tiles: tiles)
                        // A tile put back while editing is there at once.
                        .rise(delay: editing ? 0 : 0.1 + Motion.stagger(place.index, step: 0.05))
                        .accessibilitySortPriority(Double(-place.index))
                        .zIndex(topmost == place.object ? 2 : (hovered ?? focused) == .tile(place.object) ? 1 : 0)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                        .layoutValue(key: PadBentoPlaces.Frame.self, value: place.frame)
                        .layoutValue(key: PadBentoPlaces.Object.self, value: place.object)
                }
            }
            .accessibilityElement(children: .contain)
            .modifier(SpellCardEnvironment(deck: deck))
            .background(HomeProbeView(probe: probe))
            .gesture(hold(places, visible: visible))
            // Reduce Motion: nothing slides into a new spot; a tile that moved fades in there.
            .animation(reduceMotion ? nil : Motion.spring, value: places.map(\.frame))
            // Tiles that trade places leave the frames as they were.
            .animation(reduceMotion ? nil : Motion.spring, value: tiles)
            Button("Edit") { deck.startEditing() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Tokens.textSecondary)
                .padding(.horizontal, 20)
                .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                .contentShape(Rectangle())
                .accessibilityHint("Moves and hides spells, or changes the Home layout")
                .opacity(editing ? 0 : 1)
                .disabled(editing)
                .accessibilityHidden(editing)
        }
        .onChange(of: frames, initial: true) { router.hole.show(allPhotosProbe, holeOver: holes(frames)) }
    }

    // MARK: A tile

    private func tile(_ place: Place, library: SpellDeckData, tiles: [TableObject]) -> some View {
        let isLifted = lift?.item == place.object
        let spell = place.spell
        let shape = RoundedRectangle(cornerRadius: PadBento.radius, style: .continuous)
        return SpellDeckView.card(spell, size: place.style, data: library)
            .environment(\.padHoleObject, place.object)
            .environment(\.spellTileHeight, place.frame.height)
            .environment(\.spellTileRadius, PadBento.radius)
            .environment(\.spellTileFills, true)
            // The tile has a pointer effect of its own.
            .hoverEffectDisabled()
            // A small tile has no room for the largest text: its name shrinks instead of being cut.
            .dynamicTypeSize(...(place.style == .small ? DynamicTypeSize.xxLarge : .accessibility1))
            .minimumScaleFactor(0.8)
            // While editing, a tile doesn't open, its own swipes are off and its motion rests.
            .motionRests(editing)
            .allowsHitTesting(!editing)
            .accessibilityHidden(editing)
            .overlay {
                if editing {
                    // Takes the taps, so that one on a tile doesn't end editing, and speaks for the tile.
                    Color.clear
                        .contentShape(shape)
                        .onTapGesture {}
                        .accessibilityElement()
                        .accessibilityLabel(spell.title)
                        .accessibilityActions { actions(place.object, tiles: tiles) }
                }
            }
            .accessibilityActions { if !editing { actions(place.object, tiles: tiles) } }
            .overlay(alignment: .topLeading) {
                // The faces on this tile are elements of their own, so the tile's actions need one too.
                if spell == .peopleOverTime && !editing {
                    Color.clear
                        .frame(width: 124, height: Tokens.tapTarget)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(SpellID.peopleOverTime.title)
                        .accessibilityActions { actions(place.object, tiles: tiles) }
                }
            }
            .overlay(alignment: .topLeading) {
                if editing && !isLifted {
                    SpellHideButton(spell: spell) { hide(spell) }.transition(.opacity)
                }
            }
            .modifier(PadBentoKeys(spell: spell, data: library, editing: editing))
            .background { if isLifted { HomeLiftShadow(shape: shape) } }
            .modifier(
                BentoHighlight(
                    item: .tile(place.object), shape: shape, hovered: $hovered, focused: $focused, editing: editing)
            )
            .modifier(
                HomeRocking(
                    rocks: editing && !isLifted && !reduceMotion, degrees: place.style == .small ? 1.1 : 0.6,
                    index: SpellID.defaultOrder.firstIndex(of: spell) ?? 1)
            )
            .scaleEffect(isLifted ? 1.05 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLifted)
            .animation(reduceMotion ? nil : Motion.snappy, value: editing)
            .modifier(SpellMoveFade(place: reduceMotion ? place.frame : .zero, held: isLifted))
            .modifier(HomeCarried(drag: drag, lifted: isLifted))
    }

    // MARK: Opening a page

    /// Use the header button as the reference even before the grid loads. Convert at the time of the transition
    /// so scrolling, a change of window size and a tile moving all give the current position.
    private func holes(_ frames: [TableObject: CGRect]) -> (TableObject) -> PadHoleShape? {
        { [grid = probe, button = allPhotosProbe] object in
            guard let button = button.view, let window = button.window else { return nil }
            let frame: CGRect
            let corner: CGFloat
            if object == .allPhotos {
                frame = button.bounds
                corner = frame.height / 2
            } else {
                guard let grid = grid.view, grid.window === window, let tile = frames[object] else { return nil }
                frame = button.convert(tile, from: grid)
                corner = PadBento.radius
            }
            guard window.bounds.intersects(button.convert(frame, to: window)) else { return nil }
            return PadHoleShape.over(frame, corner: corner)
        }
    }

    // MARK: Changes (saved at once)

    /// What VoiceOver can do with a tile besides opening it, without starting to edit.
    @ViewBuilder private func actions(_ object: TableObject, tiles: [TableObject]) -> some View {
        Button("Move earlier") { reorder(PadBento.moving(object, earlier: true, in: order, tiles: tiles)) }
        Button("Move later") { reorder(PadBento.moving(object, earlier: false, in: order, tiles: tiles)) }
        if case .spell(let spell) = object { Button("Hide from Home") { hide(spell) } }
    }

    private func reorder(_ next: [TableObject]) {
        guard next != order else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? nil : Motion.spring) { order = next }
        PadBentoOrderStore().save(next)
    }

    private func hide(_ spell: SpellID) {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { deck.hide(spell) }
        session.sync?.changed()
    }

    // MARK: Picking a tile up

    private func hold(_ places: [Place], visible: [SpellID])
        -> HomeHoldGesture<HomeTileTouch<TableObject>>
    {
        // While editing a tile is taken sooner; a swipe has still moved too far by then, so the page scrolls.
        HomeHoldGesture(duration: editing ? 0.2 : 0.5, probe: probe, drag: drag, scrolls: true) { point in
            // The minus is for tapping, not for holding.
            if editing,
                places.contains(where: { SpellHideButton.covers(point, on: $0.frame) })
            {
                return nil
            }
            return places.first { $0.frame.contains(point) }.map {
                HomeTileTouch(item: $0.object, point: point, frame: $0.frame)
            }
        } lift: { touch in
            if editing { Haptics.tap() } else { deck.startEditing() }
            guard editing else { return nil }
            drag.translation = .zero
            topmost = touch.item
            lift = HomeLift(touch, order: order)
            return { $0 }
        } moved: { _, point in
            guard editing, let lift else { return }
            // The spots stay where they are while dragging; only who is in them changes.
            if let next = PadBento.dragging(
                lift.item, to: point, lifted: lift.order, visible: visible, frames: places.map(\.frame))
            {
                reorder(next)
            }
        } drop: { _, _ in
            // All at once: the tile's spot takes over from the drag without a jump.
            withAnimation(reduceMotion ? nil : Motion.spring) {
                lift = nil
                drag.translation = .zero
            }
        }
    }
}

/// A single highlight follows the pointer, falling back to the keyboard's focused button.
private struct BentoHighlight: ViewModifier {
    let item: BentoItem
    let shape: RoundedRectangle
    @Binding var hovered: BentoItem?
    let focused: FocusState<BentoItem?>.Binding
    var editing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isLit = !editing && (hovered ?? focused.wrappedValue) == item
        content
            .focused(focused, equals: item)
            .background {
                if isLit && !reduceMotion {
                    shape.fill(.black.opacity(0.35)).shadow(color: .black.opacity(0.55), radius: 24, y: 14)
                }
            }
            .overlay {
                shape.strokeBorder(Color(hex: 0xFFE2B4).opacity(isLit ? 0.6 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .scaleEffect(isLit && !reduceMotion ? 1.025 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLit)
            .onHover { inside in
                if inside {
                    hovered = item
                } else if hovered == item {
                    hovered = nil
                }
            }
    }
}

/// Up to six days, in one row or two columns. A short last row keeps the same tile width.
private struct PadBentoDays: View {
    let data: HomeData
    let selected: Date?
    let columns: Int
    @Binding var hovered: BentoItem?
    let focused: FocusState<BentoItem?>.Binding
    let onPick: (Date) -> Void

    var body: some View {
        let rows = (data.week.count + columns - 1) / columns
        VStack(alignment: .leading, spacing: PadBento.gap) {
            Text(data.weekTitle).sectionTitleStyle()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(height: 30)
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: PadBento.gap) {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if data.week.indices.contains(index) {
                            tile(data.week[index])
                        } else {
                            Color.clear.accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func tile(_ day: (day: Date, assets: [Asset])) -> some View {
        let isOn = day.day == selected
        let count = day.assets.count
        let label = "\(count.formatted()) \(count == 1 ? "photo" : "photos")"
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let pick = { if !isOn { onPick(day.day) } }
        return Button(action: pick) {
            Color.black
                .overlay {
                    if let asset = day.assets.first {
                        AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .thumbnail)
                            .opacity(isOn ? 1 : 0.78)
                    }
                }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalClock.string(day.day, data.weekShowsDates ? .dayMonth : .weekdayShort))
                            .font(.headline)
                        Text(label).font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .photoTextShadow()
                    .padding(12)
                }
                .overlay(alignment: .topTrailing) {
                    if day.assets.first?.isOnlyOnPhone == true { NotUploadedIcon(size: 12).padding(10) }
                }
                .clipShape(shape)
                .overlay { if isOn { shape.strokeBorder(.white, lineWidth: 3) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .onKeyPress(.return, phases: .down) { _ in
            pick()
            return .handled
        }
        .modifier(BentoHighlight(item: .day(day.day), shape: shape, hovered: $hovered, focused: focused))
        .accessibilityLabel("\(LocalClock.string(day.day, .weekdayDayMonth)), \(label)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? "" : "Shows this day in the fan")
    }
}

/// Palette's card isn't a button, so it takes keyboard focus and the keys here.
private struct PadBentoKeys: ViewModifier {
    let spell: SpellID
    let data: SpellDeckData
    let editing: Bool
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        if spell == .colorOfYear {
            content.focusable().onKeyPress(keys: [.return, .space]) { _ in
                guard !editing else { return .ignored }
                router.open(outOf: .spell(.colorOfYear)) {
                    SpellCaster.cast(.colorOfYear, data: data, router: router)
                }
                return .handled
            }
        } else {
            content
        }
    }
}

/// Places each tile in its spot's frame, and the lifted one where it was picked up.
private struct PadBentoPlaces: Layout {
    nonisolated struct Frame: LayoutValueKey { static let defaultValue = CGRect.zero }
    nonisolated struct Object: LayoutValueKey { static let defaultValue: TableObject? = nil }

    let height: CGFloat
    let lift: HomeLift<TableObject>?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            // A tile on its way out keeps the frame it had.
            var frame = view[Frame.self]
            if let lift, lift.item == view[Object.self] { frame.origin = lift.origin(of: frame.size) }
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }
}

import SwiftUI

/// Bento on iPad: today's photos and every spell as tiles in one grid that fills the window. All photos is a page of
/// its own. Spec: `docs/spells/home-bento-ipad.md`.
struct PadBentoView: View {
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Until the header has been measured, about its usual height.
    @State private var headerHeight: CGFloat = 92
    /// The tile under the pointer, and the one with keyboard focus.
    @State private var hovered: TableObject?
    @FocusState private var focused: TableObject?
    /// This iPad's order: Today and every spell, hidden ones too.
    @State private var order = PadBentoOrderStore().load()
    @State private var drag = HomeDrag()
    @State private var probe = HomeProbe()
    /// Says where the All photos button is, which isn't one of the grid's tiles.
    @State private var allPhotosProbe = HomeProbe()
    @State private var lift: HomeLift<TableObject>?
    /// The tile picked up last lies above the others, also while it settles.
    @State private var topmost: TableObject?

    /// From the window's safe top to the header.
    private static let headerTop: CGFloat = 8
    /// The height of the header's buttons.
    private static let buttonHeight: CGFloat = 52

    /// A tile in its spot.
    private struct Place: Identifiable {
        let object: TableObject
        let style: SpellTileSize
        let frame: CGRect
        /// Its spot's number, from 0, which is also where VoiceOver reads it.
        let index: Int
        var id: TableObject { object }
    }

    private var editing: Bool { deck.editing }

    var body: some View {
        let data = HomeData(session.timeline)
        let availability = deck.availability(session)
        let visible = deck.arrangement.visible { availability[$0]?.isAvailable == true }
        // Until the library is there, Today waits in its own spot of the full grid.
        let loading = deck.data == nil
        let tiles = loading ? [.today] : PadBento.tiles(visible, in: order)

        GeometryReader { window in
            let area = window.size
            let insets = window.safeAreaInsets
            let board = PadBento.Board(
                window: CGSize(
                    width: area.width + insets.leading + insets.trailing,
                    height: area.height + insets.top + insets.bottom))
            // The grid starts just under the header, whatever its height.
            let top = Self.headerTop + headerHeight + PadBento.gap
            let spots =
                loading
                ? [PadBento.spots(count: order.count, on: board)[order.firstIndex(of: .today) ?? 0]]
                : PadBento.spots(count: tiles.count, on: board)
            let grid = PadBento.grid(spots, on: board, in: CGSize(width: area.width, height: area.height - top))
            let places = zip(tiles, zip(spots, grid.frames)).enumerated().map { index, tile in
                Place(object: tile.0, style: tile.1.0.style, frame: tile.1.1, index: index)
            }
            let frames = Dictionary(uniqueKeysWithValues: places.map { ($0.object, $0.frame) })
            // Only a very short window, with cells at their lowest, has something to scroll to.
            let scrolls = grid.height > area.height - top + 0.5

            ScrollView {
                VStack(spacing: PadBento.gap) {
                    header(data)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            headerHeight = $0
                        }
                        .padding(.top, Self.headerTop)
                        .padding(.horizontal, 32)
                    PadBentoPlaces(height: grid.height, lift: lift) {
                        ForEach(places) { place in
                            tile(place, data: data, tiles: tiles)
                                // A tile put back while editing is there at once.
                                .rise(delay: editing ? 0 : 0.1 + Motion.stagger(place.index, step: 0.05))
                                .accessibilitySortPriority(Double(-place.index))
                                .zIndex(topmost == place.object ? 2 : (hovered ?? focused) == place.object ? 1 : 0)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                                .layoutValue(key: PadBentoPlaces.Frame.self, value: place.frame)
                                .layoutValue(key: PadBentoPlaces.Object.self, value: place.object)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .modifier(SpellCardEnvironment(deck: deck))
                    .background(HomeProbeView(probe: probe))
                    .onChange(of: frames, initial: true) { router.hole.show(probe, holeOver: holes(frames)) }
                    .gesture(hold(places, visible: visible, scrolls: scrolls))
                    // Reduce Motion: nothing slides into a new spot; a tile that moved fades in there.
                    .animation(reduceMotion ? nil : Motion.spring, value: places.map(\.frame))
                    // Tiles that trade places leave the frames as they were.
                    .animation(reduceMotion ? nil : Motion.spring, value: tiles)
                }
                .frame(minHeight: area.height, alignment: .top)
                .background { SpellEditEnd(deck: deck) }
            }
            .scrollDisabled(!scrolls)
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
        .onChange(of: editing) {
            if !editing { topmost = nil }
        }
        .onChange(of: data.lead.first?.id, initial: true) {
            if let lead = data.lead.first {
                session.ambient.focus(thumbhash: lead.thumbhash, key: "home-\(lead.id)")
            }
        }
    }

    // MARK: Header

    private func header(_ data: HomeData) -> some View {
        HStack(spacing: 12) {
            HomeDayTitle(lead: data.lead.first, today: data.today, oneLine: true)
                .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            if deck.data != nil {
                Button {
                    deck.startEditing()
                } label: {
                    Text("Edit")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize()
                        .padding(.horizontal, 20)
                        .frame(minHeight: Self.buttonHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityHint("Moves and hides spells, or changes the Home layout")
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

    // MARK: A tile

    private func tile(_ place: Place, data: HomeData, tiles: [TableObject]) -> some View {
        let isLifted = lift?.item == place.object
        let spell: SpellID? = if case .spell(let spell) = place.object { spell } else { nil }
        let isLit = !editing && (hovered ?? focused) == place.object
        let shape = RoundedRectangle(cornerRadius: PadBento.radius, style: .continuous)
        return content(place, data: data)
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
                        .accessibilityLabel(spell?.title ?? "Today")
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
                if editing && !isLifted, let spell {
                    SpellHideButton(spell: spell) { hide(spell) }.transition(.opacity)
                }
            }
            .modifier(PadBentoKeys(spell: spell, data: deck.data, editing: editing))
            .focused($focused, equals: place.object)
            .background {
                if isLifted {
                    HomeLiftShadow(shape: shape)
                } else if isLit {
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
                    hovered = place.object
                } else if hovered == place.object {
                    hovered = nil
                }
            }
            .modifier(
                HomeRocking(
                    rocks: editing && !isLifted && !reduceMotion, degrees: place.style == .small ? 1.1 : 0.6,
                    index: spell.flatMap(SpellID.defaultOrder.firstIndex) ?? 1)
            )
            .scaleEffect(isLifted ? 1.05 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLifted)
            .animation(reduceMotion ? nil : Motion.snappy, value: editing)
            .modifier(SpellMoveFade(place: reduceMotion ? place.frame : .zero, held: isLifted))
            .modifier(HomeCarried(drag: drag, lifted: isLifted))
    }

    @ViewBuilder private func content(_ place: Place, data: HomeData) -> some View {
        switch place.object {
        case .today:
            PadTodayTile(
                assets: data.lead, name: HomeHeader.title(for: data.lead.first?.localDate, today: data.today),
                emptyMessage: data.emptyMessage, size: place.style, resting: editing
            ) { asset, onPhoto in
                router.openViewer(asset, in: session.timeline, onPhoto: onPhoto)
            }
        case .spell(let spell):
            if let library = deck.data { SpellDeckView.card(spell, size: place.style, data: library) }
        case .allPhotos:
            // Opens from the header.
            EmptyView()
        }
    }

    // MARK: Opening a page

    /// Where a page opens out of and closes onto, in the grid: a tile's place, without what the pointer adds, or the
    /// All photos button.
    private func holes(_ frames: [TableObject: CGRect]) -> (TableObject) -> PadHoleShape? {
        { [grid = probe, button = allPhotosProbe] object in
            guard object == .allPhotos else {
                return frames[object].map { PadHoleShape.over($0, corner: PadBento.radius) }
            }
            guard let grid = grid.view, let button = button.view, button.window === grid.window else { return nil }
            let frame = grid.convert(button.bounds, from: button)
            return PadHoleShape.over(frame, corner: frame.height / 2)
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

    private func hold(_ places: [Place], visible: [SpellID], scrolls: Bool)
        -> HomeHoldGesture<HomeTileTouch<TableObject>>
    {
        // While editing a tile is taken sooner; a swipe has still moved too far by then, so the page scrolls.
        HomeHoldGesture(duration: editing ? 0.2 : 0.5, probe: probe, drag: drag, scrolls: scrolls) { point in
            guard deck.data != nil else { return nil }
            // The minus is for tapping, not for holding.
            if editing,
                places.contains(where: { $0.object != .today && SpellHideButton.covers(point, on: $0.frame) })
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

/// Palette's card isn't a button, so it takes keyboard focus and the keys here.
private struct PadBentoKeys: ViewModifier {
    let spell: SpellID?
    let data: SpellDeckData?
    let editing: Bool
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        if spell == .colorOfYear {
            content.focusable().onKeyPress(keys: [.return, .space]) { _ in
                guard !editing, let data else { return .ignored }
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

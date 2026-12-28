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
        let tiles = loading ? [.today] : PadBento.tiles(visible)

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
                ? [PadBento.spots(count: PadBento.firstOrder.count, on: board)[1]]
                : PadBento.spots(count: tiles.count, on: board)
            let grid = PadBento.grid(spots, on: board, in: CGSize(width: area.width, height: area.height - top))
            let places = zip(tiles, zip(spots, grid.frames)).enumerated().map { index, tile in
                Place(object: tile.0, style: tile.1.0.style, frame: tile.1.1, index: index)
            }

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
                    PadBentoPlaces(height: grid.height) {
                        ForEach(places) { place in
                            tile(place, data: data)
                                // A tile put back while editing is there at once.
                                .rise(delay: editing ? 0 : 0.1 + Motion.stagger(place.index, step: 0.05))
                                .accessibilitySortPriority(Double(-place.index))
                                .zIndex((hovered ?? focused) == place.object ? 1 : 0)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                                .layoutValue(key: PadBentoPlaces.Frame.self, value: place.frame)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .modifier(SpellCardEnvironment(deck: deck))
                    // Reduce Motion: nothing slides into a new spot.
                    .animation(reduceMotion ? nil : Motion.spring, value: places.map(\.frame))
                    .animation(reduceMotion ? Motion.fade : Motion.spring, value: tiles)
                }
                .frame(minHeight: area.height, alignment: .top)
                .background { SpellEditEnd(deck: deck) }
            }
            // Only a very short window, with cells at their lowest, has something to scroll to.
            .scrollDisabled(grid.height <= area.height - top + 0.5)
            .scrollIndicators(.hidden)
        }
        .background(AmbientBackground())
        // After the background, which rests with the rest while Home scrolls.
        .modifier(HomeScrollActivity())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(SpellEditChrome(deck: deck))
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
                .accessibilityHint("Hides spells, or changes the Home layout")
            }
            Button {
                Haptics.tap()
                router.push(.allPhotos)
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

    private func tile(_ place: Place, data: HomeData) -> some View {
        let spell: SpellID? = if case .spell(let spell) = place.object { spell } else { nil }
        let isLit = !editing && (hovered ?? focused) == place.object
        let shape = RoundedRectangle(cornerRadius: PadBento.radius, style: .continuous)
        return content(place, data: data)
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
                        .accessibilityActions { if let spell { hideAction(spell) } }
                }
            }
            .accessibilityActions { if !editing, let spell { hideAction(spell) } }
            .overlay(alignment: .topLeading) {
                // The faces on this tile are elements of their own, so the tile's actions need one too.
                if spell == .peopleOverTime && !editing {
                    Color.clear
                        .frame(width: 124, height: Tokens.tapTarget)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(SpellID.peopleOverTime.title)
                        .accessibilityActions { hideAction(.peopleOverTime) }
                }
            }
            .overlay(alignment: .topLeading) {
                if editing, let spell {
                    SpellHideButton(spell: spell) { hide(spell) }.transition(.opacity)
                }
            }
            .modifier(PadBentoKeys(spell: spell, data: deck.data, editing: editing))
            .focused($focused, equals: place.object)
            .background {
                if isLit {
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
                    rocks: editing && !reduceMotion, degrees: place.style == .small ? 1.1 : 0.6,
                    index: spell.flatMap(SpellID.defaultOrder.firstIndex) ?? 1)
            )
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

    // MARK: Hiding

    private func hideAction(_ spell: SpellID) -> some View {
        Button("Hide from Home") { hide(spell) }
    }

    private func hide(_ spell: SpellID) {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { deck.hide(spell) }
        session.sync?.changed()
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
                SpellCaster.cast(.colorOfYear, data: data, router: router)
                return .handled
            }
        } else {
            content
        }
    }
}

/// Places each tile in its spot's frame.
private struct PadBentoPlaces: Layout {
    nonisolated struct Frame: LayoutValueKey { static let defaultValue = CGRect.zero }

    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            // A tile on its way out keeps the frame it had.
            let frame = view[Frame.self]
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }
}

import SwiftUI

extension SpellBento {
    /// A tile under the finger while Home is edited.
    struct Lift {
        let spell: SpellID
        /// Where the finger took it, in the deck's points.
        let start: CGPoint
        /// The same place as a fraction of the tile, so the finger stays on it if the tile changes shape.
        let grab: UnitPoint
        /// The order when it was lifted, to tell whether it moved.
        let order: [SpellID]
    }
}

/// The bento's tiles, each placed from `SpellBento.frames` and keyed by its spell, so a tile stays the same
/// view when it moves to another row. It is edited in place: touching and holding a tile starts editing and
/// lifts it. Spec: `docs/spells/home-bento-arrange.md`.
struct SpellBentoDeck<Card: View>: View {
    let deck: SpellDeck
    let rows: [SpellBentoRow]
    /// The spells on Home, in the saved order.
    let visible: [SpellID]
    let columns: Int
    @ViewBuilder let card: (SpellID, SpellTileSize) -> Card

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag = HomeDrag()
    @State private var probe = HomeProbe()
    @State private var lift: SpellBento.Lift?
    /// The tile picked up last lies above the others, also while it settles.
    @State private var topmost: SpellID?
    /// The tile whose resize handle is being dragged, and its size when that started.
    @State private var resizing: (spell: SpellID, from: SpellTileSize)?

    /// What a hold takes hold of.
    private struct Touch {
        let spell: SpellID
        let point: CGPoint
        let frame: CGRect
    }

    private var editing: Bool { deck.editing }

    var body: some View {
        let sizes = SpellBento.drawnSizes(rows)
        // Heights and where tiles are against each other don't depend on the width.
        let frames = SpellBento.frames(rows, width: 1000)
        let reading = rows.flatMap(\.spells)
        SpellBentoPlaces(rows: rows, lift: lift) {
            ForEach(visible, id: \.self) { spell in
                let row = rows.firstIndex { $0.spells.contains(spell) } ?? 0
                tile(spell, size: sizes[spell] ?? spell.usualSize, frame: frames[spell] ?? .zero)
                    // A tile put back while editing is there at once.
                    .rise(delay: editing ? 0 : 0.1 + Motion.stagger(row, step: 0.08))
                    .accessibilitySortPriority(Double(-(reading.firstIndex(of: spell) ?? 0)))
                    .zIndex(topmost == spell ? 1 : 0)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                    .layoutValue(key: SpellBentoPlaces.Spell.self, value: spell)
            }
        }
        .accessibilityElement(children: .contain)
        .background(HomeProbeView(probe: probe))
        .gesture(hold)
        // Reduce Motion: nothing slides into a new place; each tile that moves fades in there.
        .animation(reduceMotion ? nil : Motion.spring, value: rows)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: visible)
        .onChange(of: editing) {
            if !editing { resizing = nil }
        }
    }

    // MARK: A tile

    private func tile(_ spell: SpellID, size: SpellTileSize, frame: CGRect) -> some View {
        let isLifted = lift?.spell == spell
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        return card(spell, size)
            .environment(\.spellTileHeight, frame.height)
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
                        .accessibilityValue(deck.arrangement.size(of: spell).title)
                        .accessibilityActions { actions(spell) }
                }
            }
            .accessibilityActions { if !editing { actions(spell) } }
            .overlay(alignment: .topLeading) {
                // The faces on this tile are elements of their own, so the tile's actions need one too.
                if spell == .peopleOverTime && !editing {
                    Color.clear
                        .frame(width: 124, height: Tokens.tapTarget)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(spell.title)
                        .accessibilityActions { actions(spell) }
                }
            }
            .overlay(alignment: .topLeading) {
                if editing && !isLifted { minus(spell).transition(.opacity) }
            }
            .overlay(alignment: .bottomTrailing) {
                if editing && !isLifted { handle(spell, radius: size.radius).transition(.opacity) }
            }
            .background {
                if isLifted {
                    shape.fill(.black.opacity(0.35)).shadow(color: .black.opacity(0.6), radius: 22, y: 16)
                }
            }
            .modifier(
                HomeRocking(
                    rocks: editing && !isLifted && resizing?.spell != spell && !reduceMotion,
                    degrees: size == .small ? 1.1 : 0.6,
                    index: SpellID.defaultOrder.firstIndex(of: spell) ?? 0)
            )
            .scaleEffect(isLifted ? 1.05 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: isLifted)
            .animation(reduceMotion ? nil : Motion.snappy, value: editing)
            .modifier(SpellMoveFade(place: reduceMotion ? frame : .zero, held: isLifted))
            .modifier(HomeCarried(drag: drag, lifted: isLifted))
    }

    private func minus(_ spell: SpellID) -> some View {
        Button {
            hide(spell)
        } label: {
            Image(systemName: "minus")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .liquidGlass(in: Circle())
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .offset(x: -SpellBentoControls.minusOutset, y: -SpellBentoControls.minusOutset)
        .accessibilityLabel("Hide \(spell.title)")
    }

    private func handle(_ spell: SpellID, radius: CGFloat) -> some View {
        SpellResizeArc(radius: radius)
            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
            .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
            .contentShape(Rectangle())
            .gesture(
                SpellResizeGesture { translation, finished in
                    resize(spell, by: translation, finished: finished)
                }
            )
            // VoiceOver has the sizes among the tile's actions.
            .accessibilityHidden(true)
    }

    // MARK: Changes (saved at once)

    private func hide(_ spell: SpellID) {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { deck.hide(spell) }
        session.sync?.changed()
    }

    private func setSize(_ size: SpellTileSize, of spell: SpellID) {
        guard size != deck.arrangement.size(of: spell) else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? nil : Motion.spring) { deck.setSize(size, of: spell) }
        session.sync?.changed()
    }

    private func move(_ spell: SpellID, earlier: Bool) {
        let order = deck.arrangement.moving(spell, earlier: earlier, shown: Set(visible))
        guard order != deck.arrangement.order else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? nil : Motion.spring) { deck.reorder(order) }
        session.sync?.changed()
    }

    private func resize(_ spell: SpellID, by translation: CGSize, finished: Bool) {
        guard editing else { return }
        let from = resizing?.spell == spell ? resizing!.from : deck.arrangement.size(of: spell)
        resizing = finished ? nil : (spell, from)
        setSize(SpellBento.resized(from, by: translation), of: spell)
    }

    /// What VoiceOver can do with a tile besides opening it, without starting to edit.
    @ViewBuilder private func actions(_ spell: SpellID) -> some View {
        Button("Move earlier") { move(spell, earlier: true) }
        Button("Move later") { move(spell, earlier: false) }
        Button("Hide from Home") { hide(spell) }
        ForEach(SpellTileSize.allCases.filter { $0 != deck.arrangement.size(of: spell) }, id: \.self) { size in
            Button("Make \(size.title.lowercased())") { setSize(size, of: spell) }
        }
    }

    // MARK: Picking a tile up

    private var hold: HomeHoldGesture<Touch> {
        // While editing a tile is taken sooner; a swipe has still moved too far by then, so the page scrolls.
        HomeHoldGesture(duration: editing ? 0.2 : 0.5, probe: probe, drag: drag, bottomCover: { deck.editBarHeight }) {
            point in
            guard deck.data != nil, let width = probe.view?.bounds.width else { return nil }
            let frames = SpellBento.frames(rows, width: width)
            // The minus and the handle are for tapping and dragging, not for holding.
            if editing, frames.values.contains(where: { SpellBentoControls.covers(point, on: $0) }) { return nil }
            return frames.first { $0.value.contains(point) }.map { Touch(spell: $0.key, point: point, frame: $0.value) }
        } lift: { touch in
            if editing { Haptics.tap() } else { deck.startEditing() }
            guard editing else { return nil }
            drag.translation = .zero
            topmost = touch.spell
            lift = SpellBento.Lift(
                spell: touch.spell, start: touch.point,
                grab: UnitPoint(
                    x: (touch.point.x - touch.frame.minX) / max(1, touch.frame.width),
                    y: (touch.point.y - touch.frame.minY) / max(1, touch.frame.height)),
                order: deck.arrangement.order)
            return { $0 }
        } moved: { touch, point in
            guard editing, let width = probe.view?.bounds.width else { return }
            let order = SpellBento.dragging(
                touch.spell, to: point, order: deck.arrangement.order, shown: Set(visible),
                sizes: deck.arrangement.sizes, columns: columns, width: width)
            guard order != deck.arrangement.order else { return }
            Haptics.tick()
            withAnimation(reduceMotion ? nil : Motion.spring) { deck.reorder(order) }
        } drop: { _, _ in
            let moved = lift.map { $0.order != deck.arrangement.order } ?? false
            // All at once: the tile's place takes over from the drag without a jump.
            withAnimation(reduceMotion ? nil : Motion.spring) {
                lift = nil
                drag.translation = .zero
            }
            if moved { session.sync?.changed() }
        }
    }
}

extension SpellTileSize {
    /// What VoiceOver calls the size.
    var title: String {
        switch self {
        case .large: "Large"
        case .wide: "Wide"
        case .small: "Small"
        }
    }
}

/// Where a tile's minus and resize handle are.
private enum SpellBentoControls {
    /// How far the minus's touch area reaches past the tile's corner.
    static let minusOutset: CGFloat = 8

    /// Whether `point` is on the minus or the handle of a tile at `frame`.
    static func covers(_ point: CGPoint, on frame: CGRect) -> Bool {
        let side = Tokens.tapTarget
        let minus = CGRect(x: frame.minX - minusOutset, y: frame.minY - minusOutset, width: side, height: side)
        let handle = CGRect(x: frame.maxX - side, y: frame.maxY - side, width: side, height: side)
        return minus.contains(point) || handle.contains(point)
    }
}

/// Places each tile where `SpellBento.frames` has it, and the lifted one where it was picked up.
private struct SpellBentoPlaces: Layout {
    nonisolated struct Spell: LayoutValueKey { static let defaultValue: SpellID? = nil }

    let rows: [SpellBentoRow]
    let lift: SpellBento.Lift?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: SpellBento.frames(rows, width: width).values.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = SpellBento.frames(rows, width: bounds.width)
        for view in subviews {
            // A tile on its way out keeps the place it had.
            guard let spell = view[Spell.self], var frame = frames[spell] else { continue }
            if let lift, lift.spell == spell {
                frame.origin = CGPoint(
                    x: lift.start.x - lift.grab.x * frame.width,
                    y: lift.start.y - lift.grab.y * frame.height)
            }
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }
}

/// Reduce Motion: a tile that moved fades in at its new place. Without it, `place` never changes.
private struct SpellMoveFade: ViewModifier {
    let place: CGRect
    /// The tile in the hand stays solid.
    let held: Bool

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: place) { view, opacity in
            view.opacity(held ? 1 : opacity)
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(1, duration: 0.3)
        }
    }
}

/// The curve along a tile's bottom trailing corner that is dragged to resize it.
private nonisolated struct SpellResizeArc: Shape {
    /// The tile's corner radius.
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), radius: radius - 1,
            startAngle: .degrees(14), endAngle: .degrees(76), clockwise: false)
        return path
    }
}

/// A drag on the resize handle, followed in the window so that the tile can move under it. The page
/// doesn't scroll from the handle.
private struct SpellResizeGesture: UIGestureRecognizerRepresentable {
    /// The translation so far, and whether the drag is over.
    let update: (CGSize, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let translation = pan.translation(in: pan.view?.window)
        let size = CGSize(width: translation.x, height: translation.y)
        switch pan.state {
        case .changed: update(size, false)
        case .ended, .cancelled, .failed: update(size, true)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
    }
}

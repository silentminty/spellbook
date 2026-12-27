import SwiftUI

/// The star at the top of the photo page. It is there when a spell fits the photo, and lit while the spells are out.
struct PhotoStar: View {
    let spells: PhotoPageSpells
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let warm = Color(hex: 0xFFD9A0)

    var body: some View {
        let isLit = spells.isOut
        ZStack {
            if !spells.shown.isEmpty {
                Button(action: action) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(isLit ? Color(hex: 0x2A1A08) : Self.warm)
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                        .background(Color(hex: 0xFFE3B8).opacity(isLit ? 1 : 0), in: Circle())
                        .barGlass(Circle())
                        .shadow(color: Self.warm.opacity(isLit ? 0.7 : 0), radius: 13)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Spells in this photo")
                .accessibilityValue("\(spells.shown.count)")
                .accessibilityHint(isLit ? "Puts the spells away" : "Shows the spells this photo belongs to")
                .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
        .animation(reduceMotion ? Motion.fade : Motion.snappy, value: spells.shown.isEmpty)
        .animation(Motion.fade, value: isLit)
    }
}

/// The spells of a photo, out of it: an arc below the photo, or a list where an arc has no room.
struct PhotoSpellsView: View {
    let spells: PhotoPageSpells
    /// The photo on the page. Only its own spells can be tapped.
    let photoID: String?
    let layout: PhotoSpellsLayout
    /// The middle of the photo, where the spells come from.
    let origin: CGPoint
    /// They come out now. Otherwise the page opened with the spells out.
    let comesOut: Bool
    /// The spell, and the middle of its button in the window.
    let open: (PhotoSpell, CGPoint) -> Void
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: SpellID?
    @State private var isOut: Bool

    private static let margin: CGFloat = 12

    init(
        spells: PhotoPageSpells, photoID: String?, layout: PhotoSpellsLayout, origin: CGPoint, comesOut: Bool,
        open: @escaping (PhotoSpell, CGPoint) -> Void, close: @escaping () -> Void
    ) {
        self.spells = spells
        self.photoID = photoID
        self.layout = layout
        self.origin = origin
        self.comesOut = comesOut
        self.open = open
        self.close = close
        _isOut = State(initialValue: !comesOut)
    }

    var body: some View {
        Group {
            if layout.kind == .arc { arc } else { list }
        }
        .frame(width: layout.spells.width, height: layout.spells.height)
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: spells.shown)
        .allowsHitTesting(spells.photoID == photoID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Spells in this photo")
        .accessibilityAction(.escape, close)
        .position(x: layout.spells.midX, y: layout.spells.midY)
        .onAppear { isOut = true }
        .task {
            guard comesOut else { return }
            // VoiceOver only finds them once they are there.
            do { try await Task.sleep(for: .seconds(0.5)) } catch { return }
            focused = spells.shown.first?.id
        }
    }

    private var arc: some View {
        let area = layout.spells.size
        let places = PhotoSpellsLayout.arc(spells.shown.count, in: area)
        let width = PhotoSpellsLayout.step(in: area.width) - 4
        return ZStack {
            ForEach(Array(spells.shown.enumerated()), id: \.element.id) { index, spell in
                let place = places[index]
                SpellButton(spell: spell, isRow: false, orb: PhotoSpellsLayout.orb, open: open)
                    .accessibilityFocused($focused, equals: spell.id)
                    .frame(width: width)
                    .modifier(
                        ComingOut(
                            isOut: isOut, index: index,
                            from: CGSize(
                                width: origin.x - layout.spells.minX - place.x,
                                height: origin.y - layout.spells.minY - place.y - PhotoSpellsLayout.orb / 2))
                    )
                    .frame(height: area.height, alignment: .top)
                    .position(x: place.x, y: place.y + area.height / 2)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4, anchor: .top).combined(with: .opacity))
            }
            if let before = spells.beforeLateOne {
                // A late spell is moving the others: a finger on its way down still gets the one it was going for.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { point in
                        guard let spell = PhotoSpellsLayout.spell(at: point, in: before, area: area) else { return }
                        open(spell, CGPoint(x: layout.spells.minX + point.x, y: layout.spells.minY + point.y))
                    }
                    .accessibilityHidden(true)
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: layout.kind == .column ? 2 : 12) {
                ForEach(Array(spells.shown.enumerated()), id: \.element.id) { index, spell in
                    SpellButton(spell: spell, isRow: true, orb: layout.kind == .column ? 36 : 52, open: open)
                        .accessibilityFocused($focused, equals: spell.id)
                        .modifier(ComingOut(isOut: isOut, index: index, from: CGSize(width: 0, height: -60)))
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Room for the shadows, which the scroll view would cut off.
            .padding(.horizontal, Self.margin).padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            }
        }
        .padding(.horizontal, -Self.margin)
    }
}

/// Out of the photo and into place, each spell a moment after the one before it.
private struct ComingOut: ViewModifier {
    let isOut: Bool
    let index: Int
    let from: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isOut || reduceMotion ? 1 : 0.2, anchor: .top)
            .offset(isOut || reduceMotion ? .zero : from)
            .opacity(isOut ? 1 : 0)
            .animation(
                reduceMotion ? Motion.fade : .spring(response: 0.4, dampingFraction: 0.72).delay(Double(index) * 0.04),
                value: isOut)
    }
}

/// One spell: its emblem on its color, its name and its line about the photo.
private struct SpellButton: View {
    let spell: PhotoSpell
    /// The words stand beside the emblem instead of under it.
    let isRow: Bool
    let orb: CGFloat
    let open: (PhotoSpell, CGPoint) -> Void
    @ScaledMetric(relativeTo: .caption) private var textSize: CGFloat = 12
    @State private var middle = CGPoint.zero

    var body: some View {
        Button {
            open(spell, middle)
        } label: {
            if isRow {
                HStack(spacing: 14) {
                    emblem
                    words(alignment: .leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Tokens.tapTarget)
                .contentShape(Rectangle())
            } else {
                VStack(spacing: 6) {
                    emblem
                    words(alignment: .center)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spell.spell.title), \(spell.line)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the spell at this photo")
    }

    private var emblem: some View {
        Image(systemName: SpellLore.emblem(spell.spell))
            .font(.system(size: orb * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: orb, height: orb)
            .background {
                Circle().fill(Self.color(spell.spell)).shadow(color: .black.opacity(0.4), radius: 8, y: 6)
            }
            .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1.5))
            .onGeometryChange(for: CGPoint.self) { geometry in
                let frame = geometry.frame(in: .global)
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: {
                middle = $0
            }
    }

    private func words(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(spell.spell.title).font(.system(size: textSize, weight: .bold))
            Text(spell.line).font(.system(size: textSize))
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(isRow ? .leading : .center)
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
    }

    /// The color of the spell's button.
    private static func color(_ spell: SpellID) -> Color {
        switch spell {
        case .wideWorld: Color(hex: 0x3B8FC4)
        case .livePortraits: Color(hex: 0xB8568A)
        case .lastTrip: Color(hex: 0x2E9A78)
        case .peopleOverTime: Color(hex: 0xD9663F)
        case .yearsAgoToday: Color(hex: 0x8A6BE0)
        case .passport: Color(hex: 0x2F6FC0)
        case .silver: Color(hex: 0xD84A66)
        case .colorOfYear: Color(hex: 0xB07A2E)
        // These don't fit a single photo.
        case .spin, .play, .impossibleDay, .goldenHour, .whereItBegan: Color(hex: 0x3C4A8C)
        }
    }
}

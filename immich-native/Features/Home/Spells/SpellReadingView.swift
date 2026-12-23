import SwiftUI

/// The "reading" layout of the Home spells: three tarot-style cards drawn for today (today's spell
/// raised in the middle) and, below them, the face-down deck of the other spells.
///
/// Tap the deck to turn its top card face up under it (each tap draws the next one, cycling); tap a
/// face-up card to cast it. The middle card's bob and the top card's sparkle are system-run loop
/// animations (a state flip with `repeatForever`); everything else is drawn once.
///
/// Geometry is the mockup's 390 pt frame, scaled down (never up) when the screen is narrower.
/// Frame y 0 is the top of the middle card.
struct SpellReadingView: View {
    /// The spells to show, in saved order.
    let visible: [SpellID]
    /// Today's spell: drawn into the middle.
    let hero: SpellID?
    /// Today's wall-clock date (`SpellDeckView.today()`).
    let today: Date

    @Environment(\.castSpell) private var cast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    /// How many cards have been drawn from the deck; nil before the first draw.
    @State private var drawn: Int?

    static var designWidth: CGFloat { 390 }
    static var cardSize: CGSize { CGSize(width: 108, height: 180) }
    private static var deckTop: CGFloat { 342 }
    private static var deckHeight: CGFloat { 240 }
    /// Room under the deck for the card it draws.
    private static var drawnRoom: CGFloat { 12 + 180 }
    /// The deck is only shown with at least this many visible spells.
    static var minimumForDeck: Int { 4 }

    private var draw: SpellReading.Draw { SpellReading.draw(visible: visible, hero: hero, today: today) }

    var body: some View {
        let draw = draw
        let hasDeck = visible.count >= Self.minimumForDeck && !draw.rest.isEmpty
        let drawnSpell = hasDeck ? drawn.map { draw.rest[$0 % draw.rest.count] } : nil
        let designHeight = hasDeck ? Self.deckTop + Self.deckHeight - 2 + (drawnSpell == nil ? 0 : Self.drawnRoom)
                                   : Self.deckTop - 40 - 24
        // The reading may run a little into the page margins, like the sky.
        let scale = min(1, (width + 40) / Self.designWidth)
        ZStack(alignment: .topLeading) {
            if !visible.isEmpty {
                cards(draw.cards)
                titleBlock
                if hasDeck { deck(rest: draw.rest, drawnSpell: drawnSpell) }
            }
        }
        .frame(width: Self.designWidth, height: designHeight, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: Self.designWidth * scale, height: designHeight * scale, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: drawnSpell)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
    }

    // MARK: The three cards

    @ViewBuilder private func cards(_ cards: [SpellID]) -> some View {
        // With three cards the middle one is today's spell; with fewer, the first one leads in the middle.
        let slots: [(spell: SpellID, slot: Slot)] = cards.count == 3
            ? [(cards[0], .left), (cards[1], .middle), (cards[2], .right)]
            : zip(cards, [Slot.middle, .right, .left]).map { ($0, $1) }
        ZStack(alignment: .topLeading) {
            ForEach(slots, id: \.spell) { item in
                ReadingSlotCard(spell: item.spell, slot: item.slot, isToday: item.spell == hero, reduceMotion: reduceMotion) { cast(item.spell) }
            }
        }
        .frame(width: Self.designWidth, height: 220, alignment: .topLeading)
    }

    // MARK: Title

    private var titleBlock: some View {
        VStack(spacing: 4) {
            Text("Drawn for \(Self.dateText(today))")
                .font(.system(size: 20, weight: .heavy)).tracking(-0.3).foregroundStyle(.white)
            Text("The three spells with the most to say today.")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
        }
        .multilineTextAlignment(.center)
        .frame(width: 342)
        .frame(width: Self.designWidth)
        .offset(y: 240)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Dec 21": `today` is a wall-clock date kept in GMT (see `LocalClock`).
    static func dateText(_ today: Date) -> String {
        today.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "GMT") ?? .gmt).month(.abbreviated).day())
    }

    // MARK: Deck

    private func deck(rest: [SpellID], drawnSpell: SpellID?) -> some View {
        let n = rest.count
        return ZStack(alignment: .topLeading) {
            ForEach(0..<n, id: \.self) { i in
                let top = i == n - 1
                // Fanned in 8-degree steps about a point well below the cards, from -4(n-1) to +4(n-1).
                // Rotate before moving: the anchor is in the card's own frame (CSS transform-origin 50% 230%).
                ReadingBack(isTop: top, reduceMotion: reduceMotion)
                    .rotationEffect(.degrees(Double(-4 * (n - 1) + 8 * i)), anchor: UnitPoint(x: 0.5, y: 2.3))
                    .offset(x: 159, y: top ? 22 : 40)
            }
            .accessibilityHidden(true)

            Text("\(n) more · tap to draw · hold to arrange")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.78))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 342)
                .frame(width: Self.designWidth)
                .offset(y: 216)
                .accessibilityHidden(true)

            // The whole fan is one button (much taller than 44 pt).
            Color.clear
                .frame(width: Self.designWidth, height: Self.deckHeight - 4)
                .contentShape(Rectangle())
                .onTapGesture { drawNext(of: n) }
                .accessibilityElement()
                .accessibilityLabel("\(n) more spells. Draw one")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { drawNext(of: n) }

            if let drawnSpell {
                ReadingDrawnCard(spell: drawnSpell, reduceMotion: reduceMotion) { cast(drawnSpell) }
                    .id(drawnSpell)
                    .frame(width: Self.designWidth)
                    .offset(y: Self.deckHeight - 2 + 12)
                    .transition(.opacity)
            }
        }
        .frame(width: Self.designWidth, height: Self.deckHeight + (drawnSpell == nil ? 0 : Self.drawnRoom), alignment: .topLeading)
        .offset(y: Self.deckTop)
    }

    private func drawNext(of count: Int) {
        guard count > 0 else { return }
        Haptics.tick()
        drawn = ((drawn ?? -1) + 1) % count
    }
}

// MARK: - Cards

private enum Slot { case left, middle, right }

/// One of the three drawn cards at its place in the fan.
private struct ReadingSlotCard: View {
    let spell: SpellID
    let slot: Slot
    let isToday: Bool
    let reduceMotion: Bool
    let cast: () -> Void

    var body: some View {
        switch slot {
        case .middle: ReadingBob(still: reduceMotion) { card }
                .offset(x: 141, y: 0).zIndex(1)
        case .left: card.rotationEffect(.degrees(-9)).offset(x: 26, y: 24)
        case .right: card.rotationEffect(.degrees(9)).offset(x: 256, y: 24)
        }
    }

    private var card: some View {
        ReadingFace(spell: spell)
            .frame(width: 108, height: 180)
            .shadow(color: .black.opacity(slot == .middle ? 0.65 : 0.6), radius: slot == .middle ? 20 : 15, y: slot == .middle ? 20 : 16)
            .shadow(color: Color(hex: 0xF3D48A).opacity(slot == .middle ? 0.35 : 0), radius: 20)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture { if SpellCaster.casts(spell) { cast() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isToday ? "Today's spell, \(spell.title)" : spell.title)
            .accessibilityHint(SpellLore.blurb(spell))
            .accessibilityAddTraits(SpellCaster.casts(spell) ? .isButton : [])
            .accessibilityAction { if SpellCaster.casts(spell) { cast() } }
    }
}

/// The middle card's bob: 8 pt up and down, 5 s a cycle.
private struct ReadingBob<Content: View>: View {
    let still: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        BookLoop(still: still, animation: .easeInOut(duration: 2.5).repeatForever(autoreverses: true)) { on in
            content().offset(y: on ? -8 : 0)
        }
    }
}

/// The face of a drawn card: gold frame, a dark panel, the spell's art and its name.
private struct ReadingFace: View {
    @Environment(Session.self) private var session
    let spell: SpellID

    var body: some View {
        let inks = SpellLore.inks(spell)
        let dark = Color(hex: inks.0)
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: Color(hex: 0xF3D48A), location: 0), .init(color: Color(hex: 0xA8792E), location: 0.45),
                                             .init(color: Color(hex: 0xE6C070), location: 0.7), .init(color: Color(hex: 0x7A5520), location: 1)],
                                     startPoint: .readingCSS(145).0, endPoint: .readingCSS(145).1))
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [dark.mix(with: .black, by: 0.58), dark.mix(with: .black, by: 0.83)],
                                     startPoint: .readingCSS(170).0, endPoint: .readingCSS(170).1))
                .padding(3)
            VStack(spacing: 8) {
                art(inks: inks)
                if spell == .lastTrip && session.trips.last == nil {
                    Text("Add your first trip").font(.caption2).multilineTextAlignment(.center)
                }
                Text(spell.title)
                    .font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).lineSpacing(-1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .padding(3 + 8)
        }
    }

    private func art(inks: (UInt32, UInt32)) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: inks.0), Color(hex: inks.1)], startPoint: .readingCSS(150).0, endPoint: .readingCSS(150).1))
            .overlay {
                let symbol = Image(systemName: SpellLore.emblem(spell)).font(.system(size: 38, weight: .semibold))
                if spell == .silver {
                    // The silver heart.
                    symbol.foregroundStyle(LinearGradient(colors: [.white, Color(hex: 0xA9B1BA)], startPoint: .top, endPoint: .bottom))
                } else {
                    symbol.foregroundStyle(.white.opacity(0.92))
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A face-down card of the deck: 72 x 116, gold frame, radial indigo back.
private struct ReadingBack: View {
    let isTop: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF3D48A), Color(hex: 0x7A5520)], startPoint: .readingCSS(145).0, endPoint: .readingCSS(145).1))
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(RadialGradient(colors: [Color(hex: isTop ? 0x3A2F8A : 0x2C2466), Color(hex: 0x120E2A)],
                                     center: .center, startRadius: 0, endRadius: 116 * 0.7))
                .padding(2)
            if isTop { ReadingSparkle(still: reduceMotion) }
        }
        .frame(width: 72, height: 116)
        .shadow(color: .black.opacity(0.5), radius: 8, y: 8)
    }
}

/// The gold four-point star on the top card, twinkling (scale 0.8 to 1.15, opacity 0.7 to 1, 2.4 s a cycle).
private struct ReadingSparkle: View {
    let still: Bool

    var body: some View {
        BookLoop(still: still, animation: .easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { on in
            SparkleShape()
                .fill(Color(hex: 0xF3D48A))
                .frame(width: 26, height: 26)
                .scaleEffect(still ? 1 : (on ? 1.15 : 0.8))
                .opacity(still ? 1 : (on ? 1 : 0.7))
        }
        .allowsHitTesting(false)
    }
}

private nonisolated struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), control: c)
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), control: c)
        p.closeSubpath()
        return p
    }
}

/// The card drawn from the deck: flips face up (a fade under Reduce Motion), then casts when tapped.
private struct ReadingDrawnCard: View {
    let spell: SpellID
    let reduceMotion: Bool
    let cast: () -> Void
    @State private var angle: Double = 0

    var body: some View {
        Group {
            if reduceMotion {
                face
            } else {
                ReadingFlip(angle: angle, face: face, back: back)
            }
        }
        .frame(width: 108, height: 180)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.6)) { angle = 180 } } }
    }

    private var face: some View {
        ReadingFace(spell: spell)
            .shadow(color: .black.opacity(0.6), radius: 15, y: 16)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture { if SpellCaster.casts(spell) { cast() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spell.title)
            .accessibilityHint(SpellLore.blurb(spell))
            .accessibilityAddTraits(SpellCaster.casts(spell) ? .isButton : [])
            .accessibilityAction { if SpellCaster.casts(spell) { cast() } }
    }

    private var back: some View {
        ReadingBack(isTop: false, reduceMotion: true)
            .scaleEffect(108.0 / 72.0)
    }
}

/// Turns a card about its vertical axis and shows its back until the turn passes 90 degrees. The
/// angle is animatable, so the system drives the turn and this small view is re-run only during it.
private struct ReadingFlip<Face: View, Back: View>: View, Animatable {
    var angle: Double
    let face: Face
    let back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            if angle < 90 {
                back.rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            } else {
                face.rotation3DEffect(.degrees(angle - 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            }
        }
    }
}

private extension UnitPoint {
    /// The start and end of a CSS `linear-gradient(<angle>deg, …)` on a box close to square.
    static func readingCSS(_ degrees: Double) -> (UnitPoint, UnitPoint) {
        let r = degrees * .pi / 180
        return (UnitPoint(x: 0.5 - sin(r) / 2, y: 0.5 + cos(r) / 2), UnitPoint(x: 0.5 + sin(r) / 2, y: 0.5 - cos(r) / 2))
    }
}

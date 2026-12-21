import SwiftUI

/// The "book" layout of the Home spells: a dark leather book that opens at today's spell, one spell
/// per page in saved order, with colored tabs on its trailing edge.
///
/// Swipe to turn the page (the page swings about its leading edge; a crossfade under Reduce Motion),
/// tap a tab to jump, tap the page to cast. The page curl and the ribbon are system-run loop
/// animations (a state flip with `repeatForever`); everything else is drawn once.
///
/// Geometry is the mockup's 390 pt frame, scaled down (never up) when the screen is narrower.
struct SpellBookView<Art: View>: View {
    /// The spells to show, in saved order.
    let visible: [SpellID]
    /// Today's spell: the book opens at its page.
    let hero: SpellID?
    /// The page the book is turned to; nil means today's spell.
    @Binding var page: Int?
    /// The subtitle shown at the foot of each page.
    let subtitle: (SpellID) -> String
    /// The spell's bento card at `.large` size.
    @ViewBuilder let art: (SpellID) -> Art

    @Environment(\.castSpell) private var cast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    /// +1 when turning forward, -1 backward. Set one step before `page` so the leaving page uses it.
    @State private var direction = 1

    static var designWidth: CGFloat { 390 }
    static var coverSize: CGSize { CGSize(width: 318, height: 528) }
    /// The names row sits 24 pt under the book, the hint 28 pt under the names (mockup: 676 / 704 in a frame whose book starts at 124).
    private static var namesTop: CGFloat { 552 }
    static var designHeight: CGFloat { namesTop + 28 + 18 }

    /// The page index the book shows, clamped to the spells there are.
    static func current(page: Int?, visible: [SpellID], hero: SpellID?) -> Int {
        guard !visible.isEmpty else { return 0 }
        let start = hero.flatMap { visible.firstIndex(of: $0) } ?? 0
        return min(max(page ?? start, 0), visible.count - 1)
    }

    private var index: Int { Self.current(page: page, visible: visible, hero: hero) }

    var body: some View {
        // The book may run a little into the page margins, like the sky.
        let scale = min(1, (width + 40) / Self.designWidth)
        ZStack(alignment: .topLeading) {
            if !visible.isEmpty {
                book
                tabs
                names
            }
        }
        .frame(width: Self.designWidth, height: Self.designHeight, alignment: .topLeading)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: Self.designWidth * scale, height: Self.designHeight * scale, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
    }

    // MARK: Book

    private var book: some View {
        ZStack(alignment: .topLeading) {
            // Cover: 318 x 528 at (24, 0), radius 10/20/20/10.
            let cover = UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
            cover
                .fill(LinearGradient(stops: [.init(color: Color(hex: 0x4A2235), location: 0), .init(color: Color(hex: 0x2A1220), location: 0.6),
                                             .init(color: Color(hex: 0x1A0A14), location: 1)],
                                     startPoint: UnitPoint(x: 0.25, y: 0.07), endPoint: UnitPoint(x: 0.75, y: 0.93)))
                .overlay(cover.strokeBorder(Color(red: 214 / 255, green: 170 / 255, blue: 90 / 255).opacity(0.35), lineWidth: 2))
                .shadow(color: .black.opacity(0.6), radius: 30, y: 30)
                .frame(width: 318, height: 528)
                .offset(x: 24, y: 0)
                .accessibilityHidden(true)

            // The page block: parchment edges showing past the page, with stacked edge lines.
            pageBlock.offset(x: 30, y: 6).accessibilityHidden(true)

            currentPage
                .frame(width: 306, height: 516)
                .offset(x: 30, y: 6)

            ribbon.offset(x: 252, y: 0)
        }
    }

    /// Gold ribbon, 16 x 532, hanging from the top of the book with a notched end; sways ±2° over 6 s.
    private var ribbon: some View {
        BookLoop(still: reduceMotion, animation: .easeInOut(duration: 3).repeatForever(autoreverses: true)) { on in
            RibbonShape()
                .fill(LinearGradient(colors: [Color(hex: 0x8A6A2A), Color(hex: 0xE6C070), Color(hex: 0x8A6A2A)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 16, height: 532)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .rotationEffect(.degrees(on ? 2 : -2), anchor: .top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pageBlock: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 14, topTrailingRadius: 14, style: .continuous)
        // Stacked page edges: copies of the block 6, 4 and 2 pt to the trailing side, drawn under it.
        return ZStack(alignment: .topLeading) {
            shape.fill(Color(hex: 0xB3A78F)).offset(x: 6)
            shape.fill(Color(hex: 0xD9CFB8)).offset(x: 4)
            shape.fill(Color(hex: 0xBFB39A)).offset(x: 2)
            shape.fill(Color(hex: 0xD9CFB8))
        }
        .frame(width: 310, height: 516)
    }

    /// The page, in a view keyed by its index so a change turns it.
    private var currentPage: some View {
        let spell = visible[index]
        return BookPage(spell: spell, index: index, count: visible.count, isHero: spell == hero, subtitle: subtitle(spell), art: art(spell),
                        reduceMotion: reduceMotion, cast: { cast(spell) })
            .id(spell)
            .transition(reduceMotion ? .opacity : direction > 0
                ? .asymmetric(insertion: .identity, removal: .modifier(active: PageTurn(angle: -100), identity: PageTurn(angle: 0)))
                : .asymmetric(insertion: .modifier(active: PageTurn(angle: -100), identity: PageTurn(angle: 0)), removal: .opacity))
            .zIndex(direction > 0 ? 0 : 1)
            .gesture(turnGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(spell.title): \(SpellLore.blurb(spell)). Page \(index + 1) of \(visible.count)")
            .accessibilityAddTraits(SpellCaster.casts(spell) ? .isButton : [])
            .accessibilityAction { if SpellCaster.casts(spell) { cast(spell) } }
            .accessibilityAdjustableAction { direction in turn(to: direction == .increment ? index + 1 : index - 1) }
    }

    private var turnGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) > 40, abs(dx) > abs(dy) * 1.5 else { return }
                turn(to: dx < 0 ? index + 1 : index - 1)
            }
    }

    private func turn(to target: Int) {
        guard visible.indices.contains(target), target != index else { return }
        Haptics.tick()
        direction = target > index ? 1 : -1
        // One step later, so the page that leaves was drawn with the new direction.
        Task { @MainActor in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .easeInOut(duration: 0.55)) { page = target }
        }
    }

    // MARK: Tabs

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(visible.enumerated()), id: \.element) { i, spell in
                        BookTab(spell: spell, current: i == index) { turn(to: i) }
                            .id(spell)
                    }
                }
                .padding(.vertical, 20)
            }
            .frame(width: 44, height: 528 - 20, alignment: .topLeading)
            .onChange(of: index) { _, _ in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { proxy.scrollTo(visible[index], anchor: .center) }
            }
            .onAppear { proxy.scrollTo(visible[index], anchor: .center) }
        }
        .offset(x: 340, y: 6)
    }

    // MARK: Names and hint

    private var names: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                if index > 0 {
                    Text(visible[index - 1].title)
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                }
                Text(visible[index].title)
                    .font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                if index < visible.count - 1 {
                    Text(visible[index + 1].title)
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(height: 20)
            Text("Swipe to turn · Hold to arrange")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                .padding(.top, 8)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: 342, alignment: .leading)
        .offset(x: 24, y: Self.namesTop)
        .accessibilityHidden(true)
    }
}

// MARK: - Page

/// Swings a view about its leading edge, seen in perspective. Angle 0 is flat on the book.
private struct PageTurn: ViewModifier {
    let angle: Double

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.5)
            .opacity(angle == 0 ? 1 : 0.85)
    }
}

/// Flips `on` once the view appears, so `animation` repeats on the change and the system runs it.
private struct BookLoop<Content: View>: View {
    let still: Bool
    let animation: Animation
    @ViewBuilder let content: (Bool) -> Content
    @State private var on = false

    var body: some View {
        content(on && !still)
            .animation(still ? nil : animation, value: on)
            .onAppear { if !still { on = true } }
            .onDisappear { on = false }
    }
}

/// One page: 306 x 516, radius 4/12/12/4.
private struct BookPage<Art: View>: View {
    let spell: SpellID
    let index: Int
    let count: Int
    let isHero: Bool
    let subtitle: String
    let art: Art
    let reduceMotion: Bool
    let cast: () -> Void

    private static var gold: Color { Color(red: 214 / 255, green: 170 / 255, blue: 90 / 255) }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 12, topTrailingRadius: 12, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(stops: [.init(color: Color(hex: 0x15121D), location: 0), .init(color: Color(hex: 0x1E1A29), location: 0.06),
                                              .init(color: Color(hex: 0x1B1726), location: 1)],
                                      startPoint: .leading, endPoint: .trailing))
            // Gutter shadow along the spine.
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .black.opacity(0.35), location: 0.45), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 24).frame(maxWidth: .infinity, alignment: .leading)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Self.gold.opacity(0.45), lineWidth: 1)
                .padding(12)

            VStack(alignment: .leading, spacing: 0) {
                Text(SpellLore.ordinal(index))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Self.gold)
                Text(spell.title)
                    .font(.system(size: 34, weight: .heavy)).tracking(-0.8).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.top, 6)
                Text(SpellLore.blurb(spell))
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
                    .lineSpacing(2)
                    .padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 246, alignment: .leading)
            .offset(x: 30, y: 34)

            art
                .environment(\.spellTileHeight, 236)
                .environment(\.spellBookArt, true)
                .environment(\.spellShowsHeroChip, isHero)
                .frame(width: 258, height: 236)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(false)
                .offset(x: 24, y: 206)

            Text(subtitle)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: 246, alignment: .leading)
                .offset(x: 30, y: 516 - 30 - 18)

            curl
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { if SpellCaster.casts(spell) { cast() } }
    }

    /// Curled corner at bottom-trailing: a 46 pt fold that grows to 60 pt now and then.
    private var curl: some View {
        BookLoop(still: reduceMotion, animation: .easeInOut(duration: 1.2).delay(2.4).repeatForever(autoreverses: true)) { on in
            CurlShape()
                .fill(LinearGradient(stops: [.init(color: Color(hex: 0xE9E0CB), location: 0.5), .init(color: Color(hex: 0xB9AD94), location: 1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.45), radius: 6, x: -4, y: -4)
                .frame(width: 46, height: 46)
                .scaleEffect(on ? 60.0 / 46.0 : 1, anchor: .bottomTrailing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private nonisolated struct RibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.97))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The folded-over flap of a page corner: a right triangle with its square corner at the top-left.
private nonisolated struct CurlShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Tab

/// A tab on the book's trailing edge: 24 x 44 pt (36 wide when current), in the spell's inks.
private struct BookTab: View {
    let spell: SpellID
    let current: Bool
    let action: () -> Void

    var body: some View {
        let inks = SpellLore.inks(spell)
        let light = Color(hex: inks.1)
        Button(action: action) {
            let r: CGFloat = current ? 10 : 8
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: inks.0), light], startPoint: .leading, endPoint: .trailing))
                .frame(width: current ? 36 : 24, height: 44)
                .shadow(color: current ? light.opacity(0.6) : .clear, radius: 8)
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spell.title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

private struct SpellBookArtKey: EnvironmentKey { static let defaultValue = false }
private struct SpellShowsHeroChipKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// True while a spell card is drawn as a book page's art: no glass behind it.
    var spellBookArt: Bool {
        get { self[SpellBookArtKey.self] }
        set { self[SpellBookArtKey.self] = newValue }
    }

    /// False hides the "Today's spell" chip on a large tile (book pages show it only for today's spell).
    var spellShowsHeroChip: Bool {
        get { self[SpellShowsHeroChipKey.self] }
        set { self[SpellShowsHeroChipKey.self] = newValue }
    }
}

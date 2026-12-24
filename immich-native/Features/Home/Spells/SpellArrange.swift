import SwiftUI

/// Full-screen "Arrange spells": a carousel of every spell that isn't shelved, available or not.
/// Earlier / Later reorder, Hide / Show keeps a spell off Home, Done closes. Every change
/// is saved through `SpellPreferences` at once, so Done only dismisses.
struct SpellArrangeView: View {
    let availability: [SpellID: SpellAvailability]
    let onCast: (SpellID) -> Void
    let onDone: () -> Void
    let onChange: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrangement: SpellPreferences.Arrangement
    @State private var selection: SpellID?

    private let prefs = SpellPreferences()
    private static let cardSize = CGSize(width: 240, height: 340)
    private static let dark = Color(hex: 0x1A0D05)

    init(availability: [SpellID: SpellAvailability], selected: SpellID? = nil, onCast: @escaping (SpellID) -> Void,
         onDone: @escaping () -> Void, onChange: @escaping () -> Void) {
        self.availability = availability
        self.onCast = onCast
        self.onDone = onDone
        self.onChange = onChange
        let arrangement = SpellPreferences().arrangement
        _arrangement = State(initialValue: arrangement)
        _selection = State(initialValue: selected ?? arrangement.order.first)
    }

    private var order: [SpellID] { arrangement.order }
    private var hidden: Set<SpellID> { arrangement.hidden }
    private var style: SpellLayoutStyle { arrangement.layout }
    private var current: SpellID { selection ?? order[0] }
    private var currentIndex: Int { order.firstIndex(of: current) ?? 0 }
    private var animation: Animation { reduceMotion ? Motion.fade : Motion.spring }

    var body: some View {
        ZStack {
            background
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Arrange spells").titleStyle(48)
                        .accessibilityAddTraits(.isHeader)
                    Text("Swipe to pick one. Hidden spells wait here.").font(.subheadline).foregroundStyle(Tokens.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                layoutSwitch.padding(.horizontal, 20).padding(.top, 14)

                Spacer(minLength: 12)
                carousel
                Spacer(minLength: 12)

                dots.frame(maxWidth: .infinity).padding(.bottom, 18)
                controls.padding(.horizontal, 20)
                Spacer(minLength: 12)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Pieces

    private var background: some View {
        ZStack {
            Tokens.ground
            // Soft glows like the Home ambient light, held still so nothing competes with the cards.
            Circle().fill(Tokens.fallbackAccent).frame(width: 300, height: 300).offset(x: -110, y: -200)
            Circle().fill(Color(hex: 0x7A4DFF)).frame(width: 280, height: 280).offset(x: 130, y: 40)
            Circle().fill(Color(hex: 0x1F5CFF).opacity(0.7)).frame(width: 260, height: 220).offset(x: -60, y: 300)
            Color(red: 5 / 255, green: 5 / 255, blue: 9 / 255).opacity(0.55)
        }
        .blur(radius: 60)
        .opacity(0.9)
        .background(Tokens.ground)
        .overlay(Color.black.opacity(0.35))
        .ignoresSafeArea()
    }

    /// Bento · Sky · Book · Reading: how Home lays the spells out, with a small still picture of the choice.
    private var layoutSwitch: some View {
        HStack(spacing: 14) {
            HStack(spacing: 0) {
                ForEach(SpellLayoutStyle.available, id: \.self) { option in
                    Text(option.title)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(option == style ? Self.dark : .white)
                        .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget)
                        .background { if option == style { Capsule().fill(Tokens.fallbackAccent) } }
                        .contentShape(Capsule())
                        .onTapGesture { setStyle(option) }
                }
            }
            .padding(3)
            .liquidGlass(in: Capsule())
            // One adjustable element for VoiceOver: swipe up or down to switch.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Home layout")
            .accessibilityValue(style.title)
            .accessibilityHint("Bento, Sky, Book or Reading. Swipe up or down to change.")
            .accessibilityAdjustableAction { direction in
                let all = SpellLayoutStyle.available
                guard let i = all.firstIndex(of: style) else { return }
                let next = direction == .increment ? i + 1 : i - 1
                if all.indices.contains(next) { setStyle(all[next]) }
            }

            LayoutPreview(style: style)
                .frame(width: 76, height: 58)
                .accessibilityHidden(true)
        }
    }

    private func setStyle(_ option: SpellLayoutStyle) {
        guard option != style else { return }
        prefs.setLayoutStyle(option)
        onChange()
        Haptics.tick()
        withAnimation(animation) { arrangement.layout = option }
    }

    private var carousel: some View {
        GeometryReader { g in
            ScrollView(.horizontal) {
                LazyHStack(spacing: -20) {
                    ForEach(order) { spell in
                        card(spell)
                            .frame(width: Self.cardSize.width, height: Self.cardSize.height)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(reduceMotion ? 1 : 1 - 0.17 * min(1, abs(phase.value)))
                                    .opacity(1 - 0.5 * min(1, abs(phase.value)))
                            }
                            .id(spell)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection, anchor: .center)
            .contentMargins(.horizontal, max(0, (g.size.width - Self.cardSize.width) / 2), for: .scrollContent)
        }
        .frame(height: Self.cardSize.height + 40)
    }

    private func card(_ spell: SpellID) -> some View {
        let info = availability[spell]
        let isAvailable = info?.isAvailable == true
        let state = arrangement.stateLine(for: spell, availability: availability)
        return ZStack(alignment: .bottomLeading) {
            SpellPreviewArt(spell: spell)
            VStack(alignment: .leading, spacing: 3) {
                Text(spell.title).font(.system(size: 18, weight: .heavy)).foregroundStyle(.white)
                Text(state).font(.footnote).foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Tokens.glassStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 30)
        .opacity(isAvailable ? 1 : 0.6)
        .saturation(isAvailable ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spell.title)
        .accessibilityValue(state)
        .accessibilityAddTraits(spell == current ? .isSelected : [])
        .accessibilityAction(named: "Move earlier") { move(spell, by: -1) }
        .accessibilityAction(named: "Move later") { move(spell, by: 1) }
        .accessibilityAction(named: hidden.contains(spell) ? "Show on Home" : "Hide from Home") { toggleHidden(spell) }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Array(order.enumerated()), id: \.element) { i, _ in
                Capsule().fill(i == currentIndex ? Color.white : Color.white.opacity(0.4))
                    .frame(width: i == currentIndex ? 18 : 6, height: 6)
            }
        }
        .animation(animation, value: currentIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spell \(currentIndex + 1) of \(order.count)")
    }

    private var controls: some View {
        let isHidden = hidden.contains(current)
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                pill("‹ Earlier", label: "Move earlier") { move(current, by: -1) }.disabled(currentIndex == 0)
                pill("Later ›", label: "Move later") { move(current, by: 1) }.disabled(currentIndex == order.count - 1)
            }
            HStack(spacing: 12) {
                pill(isHidden ? "Show on Home" : "Hide from Home") { toggleHidden(current) }
                if (current == .yearsAgoToday || current == .livePortraits), availability[current]?.isAvailable == true {
                    pill("Open", label: "Open \(current.title)") { onCast(current) }
                }
                Button(action: onDone) {
                    Text("Done").font(.system(size: 16, weight: .bold)).foregroundStyle(Self.dark)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Tokens.fallbackAccent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pill(_ title: String, label: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .liquidGlass(in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
    }

    // MARK: Changes (saved at once)

    private func move(_ spell: SpellID, by offset: Int) {
        guard let i = order.firstIndex(of: spell), order.indices.contains(i + offset) else { return }
        var reordered = order
        reordered.remove(at: i)
        reordered.insert(spell, at: i + offset)
        prefs.setOrder(reordered)
        onChange()
        Haptics.tick()
        withAnimation(animation) {
            arrangement.order = reordered
            selection = spell
        }
    }

    private func toggleHidden(_ spell: SpellID) {
        var updated = hidden
        if updated.contains(spell) { updated.remove(spell) } else { updated.insert(spell) }
        prefs.setHidden(updated)
        onChange()
        Haptics.tick()
        withAnimation(animation) { arrangement.hidden = updated }
    }
}

extension SpellID: Identifiable { var id: String { rawValue } }

// MARK: - Card art

/// A small picture of what each spell looks like, drawn from plain shapes at the carousel's card size.
private struct SpellPreviewArt: View {
    let spell: SpellID
    @Environment(Session.self) private var session

    var body: some View {
        ZStack {
            switch spell {
            case .yearsAgoToday: yearsAgo
            case .colorOfYear: colorOfYear
            case .livePortraits: livePortraits
            case .peopleOverTime: peopleOverTime
            case .lastTrip: lastTrip
            case .spin: spin
            case .play: echoes
            case .silver: silver
            case .passport: passport
            case .impossibleDay: impossibleDay
            case .wideWorld: wideWorld
            case .goldenHour: goldenHour
            case .whereItBegan: whereItBegan
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .accessibilityHidden(true)
    }

    private var background: LinearGradient {
        switch spell {
        case .yearsAgoToday: LinearGradient(colors: [Color(hex: 0x20263A), Color(hex: 0x0E1018)], startPoint: .top, endPoint: .bottom)
        case .colorOfYear: LinearGradient(colors: [Color(hex: 0x1B2230), Color(hex: 0x0B0E14)], startPoint: .top, endPoint: .bottom)
        case .livePortraits: LinearGradient(colors: [Color(hex: 0x4A3220), Color(hex: 0x110B07)], startPoint: .top, endPoint: .bottom)
        case .peopleOverTime: LinearGradient(colors: [Color(hex: 0x1D2A33), Color(hex: 0x0C1216)], startPoint: .top, endPoint: .bottom)
        case .lastTrip: LinearGradient(colors: [Color(hex: 0x16222B), Color(hex: 0x080C10)], startPoint: .top, endPoint: .bottom)
        case .spin: LinearGradient(colors: [Color(hex: 0x2A1F3D), Color(hex: 0x0E0A16)], startPoint: .top, endPoint: .bottom)
        case .play: LinearGradient(colors: [Color(hex: 0x2B2218), Color(hex: 0x100C08)], startPoint: .top, endPoint: .bottom)
        case .silver: LinearGradient(colors: [Color(hex: 0x2A2D33), Color(hex: 0x121417)], startPoint: .top, endPoint: .bottom)
        case .passport: LinearGradient(colors: [Color(hex: 0x0F4C4F), Color(hex: 0x062A2D)], startPoint: .top, endPoint: .bottom)
        case .impossibleDay: LinearGradient(colors: [Color(hex: 0x151B33), Color(hex: 0x0A0D1A)], startPoint: .top, endPoint: .bottom)
        case .wideWorld: LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0x0B1626)], startPoint: .top, endPoint: .bottom)
        case .goldenHour: LinearGradient(colors: [Color(hex: 0x2B1B3D), Color(hex: 0xD9663A)], startPoint: .top, endPoint: .bottom)
        case .whereItBegan: LinearGradient(colors: [Color(hex: 0x3A2C20), Color(hex: 0x1A120C)], startPoint: .top, endPoint: .bottom)
        }
    }

    private func tile(_ top: UInt32, _ bottom: UInt32, width: CGFloat, height: CGFloat, radius: CGFloat = 16) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: width, height: height)
    }

    private var yearsAgo: some View {
        ZStack {
            tile(0x4F4766, 0x26223A, width: 100, height: 130).rotationEffect(.degrees(-10)).offset(x: -34, y: -40)
            tile(0xF0B27A, 0xC46A4F, width: 100, height: 130).offset(x: 20, y: -34)
        }
    }

    private var colorOfYear: some View {
        let palette: [UInt32] = [0xA0785A, 0x2F5260, 0xC9A27A, 0x4F4766, 0x7D8FA3, 0x9B6B7E, 0x55705A, 0x3D5A73, 0xC46A4F, 0x6E7F63, 0x8C6A55, 0x5A6C80]
        return PaletteMiniFan(page: nil, current: nil, size: CGSize(width: 220, height: 130), sample: palette)
            .frame(maxWidth: .infinity)
            .offset(y: -50)
    }

    private func framed(_ top: UInt32, _ bottom: UInt32, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: [Color(hex: 0xF3D48A), Color(hex: 0xA8792E), Color(hex: 0xE6C070), Color(hex: 0x7A5520)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: width, height: height)
            .overlay(Rectangle().fill(LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .top, endPoint: .bottom)).padding(5))
            .shadow(color: .black.opacity(0.6), radius: 9, y: 8)
    }

    private var livePortraits: some View {
        ZStack {
            framed(0xC98D6E, 0x6B3F4F, width: 90, height: 118).offset(x: -60, y: -80)
            framed(0xF0B27A, 0x3B2B4A, width: 84, height: 66).offset(x: 46, y: -90)
            framed(0x5A7D99, 0x283C52, width: 70, height: 88).offset(x: 52, y: -10)
            framed(0x7F9A6A, 0x36472D, width: 76, height: 58).offset(x: -50, y: 22)
        }
    }

    private var peopleOverTime: some View {
        HStack(spacing: -14) {
            ForEach([(0xC98D6E, 0x6B3F4F), (0x5A7D99, 0x283C52), (0xB0798F, 0x4F2F45)], id: \.0) { c in
                Circle().fill(LinearGradient(colors: [Color(hex: UInt32(c.0)), Color(hex: UInt32(c.1))], startPoint: .top, endPoint: .bottom))
                    .frame(width: 76, height: 76).overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1.5))
            }
        }
        .offset(y: -70)
    }

    private var lastTrip: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 34, y: 150))
                p.addCurve(to: CGPoint(x: 120, y: 60), control1: CGPoint(x: 70, y: 150), control2: CGPoint(x: 70, y: 70))
                p.addCurve(to: CGPoint(x: 206, y: 110), control1: CGPoint(x: 160, y: 50), control2: CGPoint(x: 170, y: 120))
            }
            .stroke(Tokens.fallbackAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
            .frame(width: 240, height: 200)
            Circle().fill(Tokens.fallbackAccent).frame(width: 14, height: 14).offset(x: 86, y: -42)
        }
        .offset(y: -50)
    }

    private var spin: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12))
                    .frame(width: 58, height: 90)
                    .overlay(Text(["12", "06", "2019"][i]).font(.system(size: 22, weight: .heavy)).foregroundStyle(.white.opacity(0.85)))
            }
        }
        .offset(y: -60)
    }

    private var echoes: some View {
        let day = SpellDeckView.today()
        let station = session.echoes.tileStation(day: day)
        return EchoesDial(position: station?.position ?? EchoesTuning.position(of: day), strength: station == nil ? 0 : 1,
                          height: 54, scale: 0.8)
            .frame(width: 220)
            .clipShape(.rect(cornerRadius: 8))
            .offset(y: -60)
    }

    private var silver: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xF2F4F7), Color(hex: 0x9AA1AA), Color(hex: 0xE4E7EB), Color(hex: 0x6D737C)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 100, height: 128)
            .overlay(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x4A5563)).padding(8))
            .offset(y: -50)
    }

    private var passport: some View {
        ZStack {
            Circle().strokeBorder(Color(hex: 0xF2E3B3).opacity(0.8), lineWidth: 3).frame(width: 96, height: 96).rotationEffect(.degrees(-14)).offset(x: -28, y: -64)
            Circle().strokeBorder(Color(hex: 0xE8836B).opacity(0.8), lineWidth: 3).frame(width: 84, height: 84).rotationEffect(.degrees(12)).offset(x: 30, y: -30)
        }
    }

    private var impossibleDay: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 40, y: 150))
                p.addCurve(to: CGPoint(x: 190, y: 50), control1: CGPoint(x: 20, y: 40), control2: CGPoint(x: 210, y: 160))
            }
            .stroke(Tokens.fallbackAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
            .frame(width: 230, height: 200)
            Circle().fill(Tokens.fallbackAccent).frame(width: 14, height: 14).offset(x: -75, y: 50)
            Circle().fill(Tokens.fallbackAccent).frame(width: 14, height: 14).offset(x: 75, y: -50)
        }
        .offset(y: -50)
    }

    private var wideWorld: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0xE8A87C), Color(hex: 0x20324A)], startPoint: .leading, endPoint: .trailing))
            .frame(width: 210, height: 70).offset(y: -60)
    }

    private var goldenHour: some View {
        Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE29A), Color(hex: 0xFFB347)], startPoint: .top, endPoint: .bottom))
            .frame(width: 84, height: 84).offset(y: -20)
    }

    private var whereItBegan: some View {
        Rectangle().fill(Color(hex: 0xE8DCC2).opacity(0.85)).frame(width: 96, height: 116)
            .overlay(Rectangle().fill(Color(hex: 0x8C7352)).padding(.init(top: 9, leading: 9, bottom: 24, trailing: 9)))
            .rotationEffect(.degrees(5)).offset(y: -50)
    }
}

// MARK: - Layout preview

/// A miniature of the chosen Home layout. Static shapes only; the one on screen is the only one built.
private struct LayoutPreview: View {
    let style: SpellLayoutStyle

    var body: some View {
        ZStack {
            switch style {
            case .bento: bento
            case .sky: sky
            case .book: book
            case .reading: reading
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Tokens.glassStroke, lineWidth: 1))
        .id(style)
        .transition(.opacity)
    }

    private var bento: some View {
        let tile = Color.white.opacity(0.22)
        return VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Tokens.fallbackAccent.opacity(0.7)).frame(height: 20)
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tile)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tile)
            }
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tile).frame(width: 40)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tile)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.06))
    }

    private var book: some View {
        let gold = Color(red: 214 / 255, green: 170 / 255, blue: 90 / 255)
        return ZStack {
            LinearGradient(colors: [Color(hex: 0x4A2235), Color(hex: 0x1A0A14)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color(hex: 0x1E1A29))
                .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(gold.opacity(0.5), lineWidth: 0.6).padding(3))
                .frame(width: 40, height: 46).offset(x: -6)
            VStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 2, topTrailingRadius: 2)
                        .fill([Color(hex: 0xC46A4F), Color(hex: 0xD8DDE2), Color(hex: 0xFF8A8A), Color(hex: 0x5A7D99)][i])
                        .frame(width: i == 1 ? 9 : 6, height: 9)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 5)
        }
    }

    /// Three small gold-framed cards, the middle one raised, over a fan of face-down cards.
    private var reading: some View {
        let gold = LinearGradient(colors: [Color(hex: 0xF3D48A), Color(hex: 0x7A5520)], startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            LinearGradient(colors: [Color(hex: 0x1A1530), Color(hex: 0x0A0814)], startPoint: .top, endPoint: .bottom)
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Color(hex: 0x2C2466))
                    .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(gold, lineWidth: 0.6))
                    .frame(width: 8, height: 13)
                    .rotationEffect(.degrees(Double(i - 2) * 14), anchor: UnitPoint(x: 0.5, y: 2.3))
                    .offset(y: 14)
            }
            HStack(spacing: -2) {
                miniCard(0xC46A4F).rotationEffect(.degrees(-9)).offset(y: 3)
                miniCard(0xD8DDE2).zIndex(1).shadow(color: Color(hex: 0xF3D48A).opacity(0.5), radius: 3)
                miniCard(0xFF8A8A).rotationEffect(.degrees(9)).offset(y: 3)
            }
            .offset(y: -12)
        }
    }

    private func miniCard(_ ink: UInt32) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(Color(hex: ink))
            .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(Color(hex: 0xE6C070), lineWidth: 0.8))
            .frame(width: 14, height: 23)
    }

    private var sky: some View {
        Canvas { context, size in
            let stars: [(CGFloat, CGFloat, CGFloat)] = [(0.30, 0.34, 7), (0.68, 0.22, 4), (0.80, 0.62, 3.5), (0.18, 0.74, 3), (0.50, 0.80, 3.5), (0.55, 0.50, 2)]
            var line = Path()
            line.move(to: CGPoint(x: size.width * 0.30, y: size.height * 0.34))
            line.addLine(to: CGPoint(x: size.width * 0.68, y: size.height * 0.22))
            line.addLine(to: CGPoint(x: size.width * 0.80, y: size.height * 0.62))
            context.stroke(line, with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
            for (x, y, r) in stars {
                context.fill(Path(ellipseIn: CGRect(x: size.width * x - r, y: size.height * y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity(r > 3 ? 0.95 : 0.6)))
            }
        }
        .background(LinearGradient(colors: [Color(hex: 0x0B1434), Color(hex: 0x050816)], startPoint: .top, endPoint: .bottom))
    }
}

extension SpellLayoutStyle {
    /// The name the Arrange switch shows and VoiceOver reads.
    var title: String {
        switch self {
        case .bento: "Bento"
        case .sky: "Sky"
        case .book: "Book"
        case .reading: "Reading"
        }
    }
}

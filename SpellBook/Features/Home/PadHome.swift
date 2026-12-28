import SwiftUI

/// Home on a large iPhone on its side: hero composition, cards, then the All photos grid below.
struct PadHomeView: View {
    let deck: SpellDeck
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @AppStorage("padHome.level") private var levelRaw = ZoomLevel.months.rawValue
    @State private var selection = SelectionModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// The day the Pleated days fan shows. A nil selection follows today.
    @State private var pickedDay: Date?

    var body: some View {
        let data = HomeData(session.timeline)
        let shown = data.items(on: pickedDay)
        let shownDay = shown.first.map { LocalClock.startOfDay($0.localDate) }
        ZStack(alignment: .bottom) {
            TimelineGrid(store: session.timeline, levelRaw: $levelRaw, selection: selection, bottomInset: 40) {
                VStack(alignment: .leading, spacing: 24) {
                    HomeHeader(
                        lead: shown.first, today: data.today, returnLabel: data.returnLabel,
                        onToday: shownDay == data.leadDay || shownDay == nil
                            ? nil
                            : {
                                withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = nil }
                            }
                    ).rise()
                        // While the spells are arranged, the edit bar takes the header's place.
                        .opacity(deck.editing ? 0 : 1)
                        .allowsHitTesting(!deck.editing)
                        .accessibilityHidden(deck.editing)
                    PleatsHero(data: data, shown: shown) { day in
                        session.pipeline.prefetch(data.items(on: day).prefix(4).map(\.id), .preview)
                        Haptics.tick()
                        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { pickedDay = day }
                    }
                    .frame(height: 440)
                    // While editing, a tap above the spells is a tap on an empty spot.
                    .allowsHitTesting(!deck.editing)
                    SpellDeckView(columns: 4, deck: deck)
                        .padding(.trailing, 40)
                        // A tile dragged down goes over the All photos title, not under it.
                        .zIndex(1)
                    HStack(alignment: .firstTextBaseline) {
                        Text("All photos").titleStyle(60)
                        Spacer()
                        Button(selection.isSelecting ? "Done" : "Select") {
                            if selection.isSelecting { selection.done() } else { selection.isSelecting = true }
                        }
                        .buttonStyle(GlassPillStyle())
                        ZoomLevelPicker(levelRaw: $levelRaw)
                    }
                    .padding(.trailing, 40)
                }
                .padding(.top, 16)
                .background { SpellEditEnd(deck: deck) }
            }
            if selection.isSelecting {
                SelectionBar(selection: selection).frame(maxWidth: 640).padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.spring, value: selection.isSelecting)
        .background(AmbientBackground())
        // After the background, which rests with the rest while Home scrolls.
        .modifier(HomeScrollActivity())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(SpellEditChrome(deck: deck))
        .assetInspector()
        .onChange(of: shown.first?.id, initial: true) {
            if let a = shown.first { session.ambient.focus(thumbhash: a.thumbhash, key: "home-\(a.id)") }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { pickedDay = nil }
        }
    }
}

// MARK: - Pleated days

/// The chosen day's photos in a fan on the left; the recent days as folded pleats on the
/// right. Tapping a pleat deals that day into the fan.
struct PleatsHero: View {
    let data: HomeData
    /// The items of the day on show, newest first.
    let shown: [Asset]
    let onPick: (Date) -> Void
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router

    var body: some View {
        let shownDay = shown.first.map { LocalClock.startOfDay($0.localDate) }
        HStack(spacing: 18) {
            FanStackHero(assets: shown, emptyMessage: data.emptyMessage) { a in
                router.openViewer(a, in: session.timeline)
            }
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(data.week.enumerated()), id: \.element.day) { i, d in
                        Pleat(day: d.day, assets: d.assets, showsDate: data.weekShowsDates, isOn: shownDay == d.day) {
                            onPick(d.day)
                        }
                        .rise(delay: 0.1 + Motion.stagger(i, step: 0.06))
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .frame(width: 340)
        }
    }
}

/// One pleated day: thumbnails folded like an accordion. The day on show lies flat with an
/// accent ring; the others stay folded and dim.
struct Pleat: View {
    let day: Date
    let assets: [Asset]
    let showsDate: Bool
    let isOn: Bool
    let onPick: () -> Void
    @Environment(Session.self) private var session

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button {
            if !isOn { onPick() }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(LocalClock.string(day, showsDate ? .dayMonth : .weekdayShort))
                        .font(.headline.weight(.heavy)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(assets.count)").font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                        .tabular()
                }
                .frame(width: 52, alignment: .leading)
                HStack(spacing: 0) {
                    ForEach(Array(assets.prefix(7).enumerated()), id: \.element.id) { i, a in
                        AssetImage(id: a.id, thumbhash: a.thumbhash)
                            .frame(width: 38, height: 56)
                            .clipped()
                            .overlay(
                                LinearGradient(
                                    colors: [.black.opacity(isOn || i % 2 == 0 ? 0 : 0.35), .clear],
                                    startPoint: .leading, endPoint: .trailing)
                            )
                            .rotation3DEffect(
                                .degrees(isOn ? 0 : (i % 2 == 0 ? 28 : -28)), axis: (x: 0, y: 1, z: 0), perspective: 0.5
                            )
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer(minLength: 0)
            }
            .padding(10)
            .glass(cornerRadius: 20, fill: isOn ? 0.14 : 0.08)
            .overlay(shape.strokeBorder(isOn ? session.ambient.accent : .clear, lineWidth: 2.5))
            .shadow(color: isOn ? session.ambient.accent.opacity(0.45) : .clear, radius: 12, y: 4)
            .saturation(isOn ? 1 : 0.55)
            .opacity(isOn ? 1 : 0.7)
            .scaleEffect(isOn ? 1 : 0.97)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(LocalClock.string(day, .weekdayDayMonth)), \(assets.count) items")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? "" : "Shows this day in the fan")
    }
}

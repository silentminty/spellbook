import SwiftUI
import UIKit

/// Years ago today. On iPhone the years are inside each other (`YearsDepthTile`); iPad keeps the date, how many years
/// and photos, and a small fan with one card per year until the iPad pass.
struct YearsAgoTodayCard: View {
    let size: SpellTileSize
    let groups: [Spells.YearGroup]  // newest year first
    let today: Date
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frontYear: Int?
    @State private var drag: CGFloat = 0
    @State private var fanOnScreen = false
    /// The sharp photos are loaded from the first time the tile is on screen.
    @State private var hasBeenSeen = false
    @State private var motion = YearsDepthMotion()
    @State private var peopleDay: Int?
    @State private var peopleByAssetID: YearsAgoTodayPeopleStore.PeopleByAssetID = [:]

    private var summary: String { SpellSubtitle.yearsAgo(groups: groups) }
    private var isDepth: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var canSwipe: Bool { groups.count > 1 }
    private var years: [Int] { groups.map(\.year) }
    private var fanYears: YearsAgoTodayNavigation.Fan { YearsAgoTodayNavigation.fan(years, front: frontYear) }
    /// The fan's cards, front first: the front year, then the older year (left), then the newer year (right).
    private var fanCards: [(group: Spells.YearGroup, slot: Slot)] {
        let fan = fanYears
        return [(fan.front, Slot.front), (fan.older, .older), (fan.newer, .newer)].compactMap { year, slot in
            guard let year, let group = groups.first(where: { $0.year == year }) else { return nil }
            return (group, slot)
        }
    }
    private var frontYearShown: Int? { fanYears.front }
    private var frontSubtitle: String? { frontYearShown.map(subtitle) }
    private var frontIndex: Int { frontYearShown.flatMap(years.firstIndex(of:)) ?? 0 }
    /// The years whose photos are on the tile.
    private var tileIndices: Range<Int> { YearsWindows.indices(around: frontIndex, count: groups.count) }
    private var tileYears: [Int] { isDepth ? tileIndices.map { years[$0] } : fanCards.map(\.group.year) }

    private func subtitle(_ year: Int) -> String { Spells.yearsAgoTodaySubtitle(LocalClock.year(today) - year) }

    private struct Lookup: Equatable {
        let dayKey: Int
        let years: [Int]
        let shouldLoad: Bool
    }

    /// Front card in the middle, the older year peeking out on the left and the newer year on the right (a timeline).
    private enum Slot: Int {
        case front, older, newer

        var x: CGFloat { [0, -36, 36][rawValue] }
        var tilt: Double { [0, -10, 10][rawValue] }
        var zIndex: Double { [3, 2, 1][rawValue] }
    }

    var body: some View {
        let online = app.network.isOnline
        let lookup = Lookup(
            dayKey: LocalClock.dayKey(today), years: tileYears.sorted(),
            shouldLoad: online && fanOnScreen)
        interactiveCard(people: online && peopleDay == lookup.dayKey ? peopleByAssetID : nil)
            .onScrollVisibilityChange(threshold: 0.05) {
                fanOnScreen = $0
                if $0 { hasBeenSeen = true }
            }
            .onChange(of: lookup.dayKey) {
                frontYear = nil
                motion.position = 0
            }
            // Photos came or went: the same year stays in front, wherever it is now.
            .onChange(of: years) { motion.position = Double(frontIndex) }
            .task(id: lookup) { await fetchPeople(lookup) }
    }

    @ViewBuilder private func interactiveCard(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        if canSwipe {
            card(people: people)
                .gesture(swipe)
                .accessibilityHint("Double-tap to open. Swipe up or down to change year.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(.older)
                    case .decrement: move(.newer)
                    @unknown default: break
                    }
                }
        } else if isDepth {
            // One year has nowhere to go, but the swipe must not count as a tap and open the page.
            card(people: people).gesture(swipe)
        } else {
            card(people: people)
        }
    }

    private var swipe: HorizontalPan {
        HorizontalPan { translation, finished in
            if finished {
                move(YearsAgoTodayNavigation.swipeStep(translation))
            } else if reduceMotion {
                return
            } else if isDepth {
                motion.position = YearsWindows.position(
                    dragging: translation.width, from: frontIndex, count: groups.count, tileWidth: motion.tileWidth)
            } else {
                // Past either end there is no card to pull in: the front card only gives a little.
                let pullsNewer = translation.width < 0
                let hasNext = pullsNewer ? fanYears.newer != nil : fanYears.older != nil
                drag = hasNext ? translation.width : translation.width * 0.25
            }
        }
    }

    private func card(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        Button {
            SpellCaster.openYearsAgoToday(today: today, initialYear: frontYearShown, router: router)
        } label: {
            SpellCardShell(size: size, glass: !isDepth) {
                if isDepth {
                    depthTile(people: people)
                } else {
                    fanTile(people: people)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Years ago today, \(summary)")
        .accessibilityValue(frontYearShown.map { "\(String($0)), \(frontSubtitle ?? "")" } ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            SpellCaster.openYearsAgoToday(today: today, initialYear: frontYearShown, router: router)
        }
    }

    private func depthTile(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        let layers = tileIndices.compactMap { index in
            Spells.yearsAgoTodayCover(groups[index].assets, peopleByAssetID: people).map {
                YearsDepthTile.Layer(index: index, year: groups[index].year, cover: $0)
            }
        }
        let day = LocalClock.string(today, .dayMonth)
        return YearsDepthTile(
            size: size, layers: layers, kickers: years.map { "\(day) · \(subtitle($0))" }, front: frontIndex,
            motion: motion, loadsSharp: hasBeenSeen)
    }

    @ViewBuilder private func fanTile(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        switch size {
        case .large:
            GeometryReader { g in
                // Half as wide and no taller than usual (two large tiles side by side on iPad), the big fan
                // would lie behind the title: a small one goes in the corner above it.
                if g.size.width < 320 && g.size.height < 260 {
                    ZStack(alignment: .bottomLeading) {
                        scaledFan(0.66, people: people)
                            .padding(.top, 10).padding(.trailing, 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        titleBlock(titleFont: .headline).padding(.leading, 18).padding(.bottom, 14)
                    }
                } else {
                    // A big fan on the right, the title bottom-leading over a dark fade.
                    ZStack(alignment: .bottomLeading) {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0); scaledFan(1.2, people: people)
                        }
                        .padding(.trailing, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.6), location: 0),
                                .init(color: .black.opacity(0.35), location: 0.45),
                                .init(color: .clear, location: 0.75),
                            ], startPoint: .leading, endPoint: .trailing
                        )
                        .allowsHitTesting(false)
                        titleBlock(titleFont: .title3).padding(.leading, 18).padding(.bottom, 16)
                    }
                }
            }
        case .wide:
            HStack(alignment: .center, spacing: 0) {
                titleBlock(titleFont: .headline)
                Spacer(minLength: 0)
                scaledFan(0.6, people: people)
            }
            .padding(.leading, 18).padding(.trailing, 12)
        case .small:
            ZStack(alignment: .bottomTrailing) {
                titleBlock(titleFont: .subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                scaledFan(0.45, people: people)
            }
            .padding(.leading, 16).padding(.top, 14).padding(.trailing, 8).padding(.bottom, 8)
        }
    }

    private func fetchPeople(_ lookup: Lookup) async {
        if peopleDay != lookup.dayKey {
            peopleDay = lookup.dayKey
            peopleByAssetID = [:]
        }
        guard lookup.shouldLoad else { return }
        let store = session.yearsAgoTodayPeople
        let day = today
        await withTaskGroup(of: YearsAgoTodayPeopleStore.PeopleByAssetID.self) { tasks in
            for year in lookup.years {
                tasks.addTask { await store.people(today: day, years: [year]) }
            }
            for await people in tasks where !Task.isCancelled {
                peopleByAssetID.merge(people, uniquingKeysWith: { _, new in new })
            }
        }
    }

    private func move(_ step: YearsAgoTodayNavigation.Step?) {
        let next = step.flatMap { YearsAgoTodayNavigation.nextYear(years, front: frontYear, step: $0) }
        // No bounce for the windows: past its year, the photo behind would show around the edges.
        let settle = isDepth ? Animation.smooth(duration: 0.55) : Motion.spring
        withAnimation(reduceMotion ? Motion.fade : settle) {
            drag = 0
            if let next { frontYear = next }
            motion.position = Double(next.flatMap(years.firstIndex(of:)) ?? frontIndex)
        }
        if next != nil { Haptics.tick() }
    }

    private func titleBlock(titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The spell's icon before the date line (the same emblem as the back orb).
            Label {
                Text(LocalClock.string(today, .dayMonth))
            } icon: {
                Image(systemName: SpellLore.emblem(.yearsAgoToday))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text("Years ago today").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(summary).font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
                .tabular()
            if let frontSubtitle {
                Text(frontSubtitle).font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            }
        }
    }

    /// The fan drawn at its full 164 × 130 and scaled to fit the tile.
    private func scaledFan(_ scale: CGFloat, people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        Group {
            if reduceMotion {
                fan(people: people).id(frontYearShown).transition(.opacity)
            } else {
                fan(people: people)
            }
        }
        .frame(width: 164, height: 130)
        .scaleEffect(scale)
        .frame(width: 164 * scale, height: 130 * scale)
    }

    private func fan(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        ZStack {
            ForEach(fanCards, id: \.group.year) { g, slot in
                if let a = Spells.yearsAgoTodayCover(g.assets, peopleByAssetID: people) {
                    let isFront = slot == .front
                    ZStack {
                        AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                            .id(a.id)
                            .transition(.opacity)
                    }
                    .animation(Motion.fade, value: a.id)
                    .frame(width: 92, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(
                            Color.white.opacity(0.25), lineWidth: 1)
                    )
                    .overlay(alignment: .bottomLeading) {
                        Text(String(g.year)).font(.caption.weight(.bold)).foregroundStyle(.white).tabular()
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Color.black.opacity(0.45), in: Capsule())
                            .padding(8)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
                    .bob(amplitude: 3, period: 4.5, phase: Double(slot.rawValue) * 0.3)
                    .rotation3DEffect(
                        .degrees(isFront ? Double(drag / 12) : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.3
                    )
                    .rotationEffect(.degrees(slot.tilt))
                    .offset(x: slot.x + (isFront ? drag : 0))
                    .zIndex(slot.zIndex)
                    .transition(.opacity)
                }
            }
        }
    }
}

/// Icon then text, tight, for a card's small kicker line.
struct SpellKickerLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

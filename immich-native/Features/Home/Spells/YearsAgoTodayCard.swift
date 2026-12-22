import SwiftUI
import UIKit

/// Years ago today: today's date, how many years and photos, and a small fan with one card per year.
struct YearsAgoTodayCard: View {
    let size: SpellTileSize
    let groups: [Spells.YearGroup]     // newest year first
    let today: Date
    let allowsFanSwipe: Bool
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frontYear: Int?
    @State private var drag: CGFloat = 0
    @State private var fanOnScreen = false
    @State private var peopleDay: Int?
    @State private var peopleByAssetID: YearsAgoTodayPeopleStore.PeopleByAssetID = [:]

    private var summary: String { SpellSubtitle.yearsAgo(groups: groups) }
    private var canSwipe: Bool { allowsFanSwipe && groups.count > 1 }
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
    private var frontSubtitle: String? {
        frontYearShown.map { Spells.yearsAgoTodaySubtitle(LocalClock.year(today) - $0) }
    }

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
        let lookup = Lookup(dayKey: LocalClock.dayKey(today), years: fanCards.map(\.group.year).sorted(), shouldLoad: online && fanOnScreen)
        interactiveCard(people: online && peopleDay == lookup.dayKey ? peopleByAssetID : nil)
            .onScrollVisibilityChange(threshold: 0.05) { fanOnScreen = $0 }
            .onChange(of: lookup.dayKey) { frontYear = nil }
            .task(id: lookup) { await fetchPeople(lookup) }
    }

    @ViewBuilder private func interactiveCard(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        if canSwipe {
            card(people: people)
                .gesture(YearsAgoTodayFanPan { translation, finished in
                    if finished {
                        move(YearsAgoTodayNavigation.swipeStep(translation))
                    } else if !reduceMotion {
                        // Past either end there is no card to pull in: the front card only gives a little.
                        let pullsNewer = translation.width < 0
                        let hasNext = pullsNewer ? fanYears.newer != nil : fanYears.older != nil
                        drag = hasNext ? translation.width : translation.width * 0.25
                    }
                })
                .accessibilityHint("Double-tap to open. Swipe up or down to change year.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(.older)
                    case .decrement: move(.newer)
                    @unknown default: break
                    }
                }
        } else {
            card(people: people)
        }
    }

    private func card(people: YearsAgoTodayPeopleStore.PeopleByAssetID?) -> some View {
        Button {
            SpellCaster.openYearsAgoToday(today: today, initialYear: frontYearShown, router: router)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    // A big fan on the right, the title bottom-leading over a dark fade.
                    ZStack(alignment: .bottomLeading) {
                        HStack(spacing: 0) { Spacer(minLength: 0); scaledFan(1.2, people: people) }
                            .padding(.trailing, 10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .black.opacity(0.35), location: 0.45),
                                               .init(color: .clear, location: 0.75)], startPoint: .leading, endPoint: .trailing)
                            .allowsHitTesting(false)
                        titleBlock(titleFont: .title3).padding(.leading, 18).padding(.bottom, 16)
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
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Years ago today, \(summary)")
        .accessibilityValue(frontYearShown.map { "\($0), \(frontSubtitle ?? "")" } ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            SpellCaster.openYearsAgoToday(today: today, initialYear: frontYearShown, router: router)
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
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) {
            drag = 0
            if let next { frontYear = next }
        }
        if next != nil { Haptics.tick() }
    }

    private func titleBlock(titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The spell's icon before the date line (the same emblem as the Book, Arrange and the back orb).
            Label {
                Text(LocalClock.string(today, .dayMonth))
            } icon: {
                Image(systemName: SpellLore.emblem(.yearsAgoToday))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text("Years ago today").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(summary).font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8).tabular()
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
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        .overlay(alignment: .bottomLeading) {
                            Text(String(g.year)).font(.caption.weight(.bold)).foregroundStyle(.white).tabular()
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Color.black.opacity(0.45), in: Capsule())
                                .padding(8)
                        }
                        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
                        .bob(amplitude: 3, period: 4.5, phase: Double(slot.rawValue) * 0.3)
                        .rotation3DEffect(.degrees(isFront ? Double(drag / 12) : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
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
private struct SpellKickerLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// Recognizes the initial horizontal drag before the ancestor ScrollView can claim it.
private struct YearsAgoTodayFanPan: UIGestureRecognizerRepresentable {
    let update: (CGSize, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let translation = pan.translation(in: pan.view)
        let size = CGSize(width: translation.x, height: translation.y)
        switch pan.state {
        case .began, .changed: update(size, false)
        case .ended: update(size, true)
        case .cancelled, .failed: update(.zero, true)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return LibraryDragSelect.startsPainting(translation: pan.translation(in: pan.view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
    }
}

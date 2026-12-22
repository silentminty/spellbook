import SwiftUI

/// Where the People page's ruler (and the Live portraits wall's) draws its ticks. Every year fits the width, so a drag
/// can reach any of them. One year can be open: its twelve months take most of the width and the other years squeeze
/// to either side. Ticks go in the order `years` is given; with `newestFirst` the open year's months run December to
/// January, to match years given newest first.
nonisolated struct PeopleRulerLayout: Equatable {
    enum Kind: Hashable {
        case year(Int)
        /// A month key (yyyymm).
        case month(Int)
    }

    struct Tick: Equatable {
        let kind: Kind
        let x: CGFloat
        let slot: CGFloat
    }

    static let maxSlot: CGFloat = 52
    static let minSqueezed: CGFloat = 6

    let ticks: [Tick]
    /// The open year's span (its months), if a year is open.
    let open: ClosedRange<CGFloat>?

    /// The width the open year's months take.
    static func openWidth(width: CGFloat, otherYears: Int) -> CGFloat {
        otherYears == 0 ? min(width, 12 * maxSlot) : min(width * 0.62, 12 * 30)
    }

    /// `anchor`: where the open year's months should start (a drag keeps the month it is on under the finger);
    /// nil places the open year where its share of the years would put it.
    init(years: [Int], open openYear: Int?, anchor: CGFloat?, width: CGFloat, newestFirst: Bool = false) {
        guard !years.isEmpty, width > 0 else {
            ticks = []
            open = nil
            return
        }
        guard let openYear, let index = years.firstIndex(of: openYear) else {
            let slot = min(Self.maxSlot, width / CGFloat(years.count))
            let start = (width - slot * CGFloat(years.count)) / 2
            ticks = years.enumerated().map { i, year in
                Tick(kind: .year(year), x: start + slot * (CGFloat(i) + 0.5), slot: slot)
            }
            open = nil
            return
        }
        let left = index, right = years.count - index - 1
        let monthsWidth = Self.openWidth(width: width, otherYears: left + right)
        let start: CGFloat
        if left + right == 0 {
            start = (width - monthsWidth) / 2
        } else if left == 0 {
            start = 0
        } else if right == 0 {
            start = width - monthsWidth
        } else {
            let lowest = CGFloat(left) * Self.minSqueezed
            let highest = width - monthsWidth - CGFloat(right) * Self.minSqueezed
            let natural = (width - monthsWidth) * CGFloat(left) / CGFloat(left + right)
            start = min(max(anchor ?? natural, lowest), highest)
        }
        var ticks: [Tick] = []
        if left > 0 {
            let slot = start / CGFloat(left)
            for i in 0..<left { ticks.append(Tick(kind: .year(years[i]), x: slot * (CGFloat(i) + 0.5), slot: slot)) }
        }
        let monthSlot = monthsWidth / 12
        for m in 0..<12 {
            let month = newestFirst ? 12 - m : m + 1
            ticks.append(Tick(kind: .month(openYear * 100 + month), x: start + monthSlot * (CGFloat(m) + 0.5), slot: monthSlot))
        }
        if right > 0 {
            let rightStart = start + monthsWidth
            let slot = (width - rightStart) / CGFloat(right)
            for j in 0..<right {
                ticks.append(Tick(kind: .year(years[index + 1 + j]), x: rightStart + slot * (CGFloat(j) + 0.5), slot: slot))
            }
        }
        self.ticks = ticks
        open = start...(start + monthsWidth)
    }

    /// The tick nearest to `x`.
    func tick(at x: CGFloat) -> Tick? {
        ticks.min { abs($0.x - x) < abs($1.x - x) }
    }

    /// Which ticks get a label: the current one first, then any that keep `gap` from those already labeled.
    func labeled(current: Kind?, gap: CGFloat, eligible: (Tick) -> Bool = { _ in true }) -> Set<Kind> {
        var chosen: [Tick] = []
        if let current, let tick = ticks.first(where: { $0.kind == current }) { chosen.append(tick) }
        for tick in ticks where tick.kind != current && eligible(tick) {
            if chosen.allSatisfy({ abs($0.x - tick.x) >= gap }) { chosen.append(tick) }
        }
        return Set(chosen.map(\.kind))
    }
}

/// The ruler under the People photo: tap a year for its first pick, tap the current year to open its months (tap the
/// current month to close them). Drag along it to flip through the picks; rest on a year to open its months under
/// the finger, and keep dragging past its ends into the next year's months.
struct PeopleRuler: View {
    let timeline: PersonTimeline
    /// The shown photo's month key (yyyymm).
    let photoMonth: Int?
    let openYear: Int?
    let anchor: CGFloat?
    let showYear: (Int) -> Void
    let showMonth: (Int) -> Void
    /// Open a year's months (nil closes them), with where its months should start.
    let setOpen: (Int?, CGFloat?) -> Void
    let touched: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: DragState?

    private struct DragState {
        var axisDecided = false
        var scrubbing = false
        var lastKind: PeopleRulerLayout.Kind?
        var lastX: CGFloat = 0
        var restX: CGFloat = 0
        var restTask: Task<Void, Never>?
    }

    private static let height: CGFloat = DialStyle.height
    private static let restDelay: Duration = .milliseconds(450)

    var body: some View {
        GeometryReader { geo in
            let layout = PeopleRulerLayout(years: timeline.years.map(\.id), open: openYear, anchor: anchor, width: geo.size.width)
            let current = currentKind
            let labels = layout.labeled(current: current, gap: 30) { tick in
                if case .year = tick.kind, openYear != nil { return tick.slot >= 22 }
                return true
            }
            let counts = layout.labeled(current: current, gap: 42) { tick in
                if case .year = tick.kind, openYear != nil { return false }
                return count(of: tick.kind) > 0
            }
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(layout.ticks, id: \.kind) { tick in
                    tickView(tick, current: tick.kind == current, label: labels.contains(tick.kind),
                             count: counts.contains(tick.kind))
                        .position(x: tick.x, y: Self.height / 2)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: openYear)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: anchor)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(layout, width: geo.size.width))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap(at: $0.location.x, in: layout, width: geo.size.width) })
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to move. Drag to flip through the years.")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: openYear == nil ? "Show months" : "Show years") {
            if openYear == nil, let year = photoMonth.map({ $0 / 100 }) { setOpen(year, nil) } else { setOpen(nil, nil) }
        }
    }

    // MARK: Ticks

    private var currentKind: PeopleRulerLayout.Kind? {
        guard let photoMonth else { return nil }
        return openYear == photoMonth / 100 ? .month(photoMonth) : .year(photoMonth / 100)
    }

    private func month(_ key: Int) -> PersonTimeline.Month? {
        timeline.years.first { $0.id == key / 100 }?.months.first { $0.id == key }
    }

    private func count(of kind: PeopleRulerLayout.Kind) -> Int {
        switch kind {
        case .year(let year): timeline.years.first { $0.id == year }?.count ?? 0
        case .month(let key): month(key)?.assets.count ?? 0
        }
    }

    private func tickView(_ tick: PeopleRulerLayout.Tick, current: Bool, label: Bool, count showCount: Bool) -> some View {
        let n = count(of: tick.kind)
        let squeezed = openYear != nil && { if case .year = tick.kind { return true } else { return false } }()
        let text: String = switch tick.kind {
        case .year(let year): String(format: "’%02d", year % 100)
        case .month(let key): LocalClock.string(LocalClock.date(year: key / 100, month: key % 100), .monthShort)
        }
        let color = current ? Color.white : Tokens.textSecondary
        return VStack(spacing: 3) {
            Text(text).font(.caption.weight(current ? .bold : .medium))
                .opacity(label ? 1 : 0)
                .fixedSize()
            Capsule()
                .fill(color)
                .frame(width: current ? 2 : 1, height: current ? 17 : 9)
                .frame(height: 17, alignment: .bottom)
            Text(n.formatted()).font(.caption2).monospacedDigit()
                .opacity(showCount ? 0.85 : 0)
                .fixedSize()
        }
        .foregroundStyle(color)
        .opacity(n == 0 ? 0.3 : squeezed ? 0.6 : 1)
    }

    // MARK: Gestures

    private func tap(at x: CGFloat, in layout: PeopleRulerLayout, width: CGFloat) {
        guard drag == nil, let tick = layout.tick(at: x) else { return }
        touched()
        Haptics.tick()
        switch tick.kind {
        case .year(let year):
            if openYear == nil, photoMonth.map({ $0 / 100 }) == year {
                setOpen(year, tick.x - PeopleRulerLayout.openWidth(width: width, otherYears: timeline.years.count - 1) / 2)
            } else {
                showYear(year)
            }
        case .month(let key):
            if key == photoMonth {
                setOpen(nil, nil)
            } else if count(of: .month(key)) > 0 {
                showMonth(key)
            }
        }
    }

    private func dragGesture(_ layout: PeopleRulerLayout, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                var state = drag ?? DragState()
                if !state.axisDecided {
                    state.axisDecided = true
                    // A mostly vertical drag is the page scrolling, not a scrub.
                    state.scrubbing = abs(value.translation.width) >= abs(value.translation.height)
                    if state.scrubbing { touched() }
                }
                guard state.scrubbing else { drag = state; return }
                let x = value.location.x
                let movingRight = x >= state.lastX
                state.lastX = x
                if let tick = layout.tick(at: x), tick.kind != state.lastKind {
                    state.lastKind = tick.kind
                    scrub(to: tick, x: x, movingRight: movingRight, layout: layout)
                }
                // Resting on a year opens its months under the finger.
                if abs(x - state.restX) > 4 || state.restTask == nil {
                    state.restX = x
                    state.restTask?.cancel()
                    state.restTask = openYear == nil ? Task { @MainActor in
                        try? await Task.sleep(for: Self.restDelay)
                        guard !Task.isCancelled, let current = drag, current.scrubbing,
                              let tick = layout.tick(at: current.lastX), case .year(let year) = tick.kind,
                              photoMonth.map({ $0 / 100 }) == year else { return }
                        Haptics.tap()
                        let monthsWidth = PeopleRulerLayout.openWidth(width: width, otherYears: timeline.years.count - 1)
                        setOpen(year, current.lastX - monthsWidth / 2)
                        drag?.lastKind = nil
                    } : nil
                }
                drag = state
            }
            .onEnded { _ in
                drag?.restTask?.cancel()
                drag = nil
            }
    }

    private func scrub(to tick: PeopleRulerLayout.Tick, x: CGFloat, movingRight: Bool, layout: PeopleRulerLayout) {
        switch tick.kind {
        case .month(let key):
            guard count(of: .month(key)) > 0, key != photoMonth else { return }
            Haptics.tick()
            showMonth(key)
        case .year(let year):
            if openYear != nil, let months = timeline.years.first(where: { $0.id == year })?.months,
               let entry = movingRight ? months.first : months.last {
                // Past the open year's end: carry on into this year's months, its first (or last) month at the finger.
                Haptics.tick()
                let monthsWidth = layout.open.map { $0.upperBound - $0.lowerBound } ?? 0
                setOpen(year, movingRight ? x - monthsWidth / 24 : x - monthsWidth * 23 / 24)
                showMonth(entry.id)
            } else if photoMonth.map({ $0 / 100 }) != year {
                Haptics.tick()
                showYear(year)
            }
        }
    }

    // MARK: VoiceOver

    private var accessibilityValue: String {
        guard let photoMonth else { return "" }
        if openYear != nil {
            let date = LocalClock.date(year: photoMonth / 100, month: photoMonth % 100)
            return "\(LocalClock.string(date, .monthLongYear)), \(SpellSubtitle.photoCount(count(of: .month(photoMonth))))"
        }
        let year = photoMonth / 100
        return "\(String(year)), \(SpellSubtitle.photoCount(count(of: .year(year))))"
    }

    private func step(_ direction: Int) {
        guard let photoMonth else { return }
        touched()
        if openYear != nil {
            let keys = timeline.years.flatMap { $0.months.map(\.id) }
            let next = direction > 0 ? keys.first { $0 > photoMonth } : keys.last { $0 < photoMonth }
            if let next { showMonth(next) }
        } else {
            let years = timeline.years.map(\.id)
            let year = photoMonth / 100
            let next = direction > 0 ? years.first { $0 > year } : years.last { $0 < year }
            if let next { showYear(next) }
        }
    }
}

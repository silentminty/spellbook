import SwiftUI

/// The gallery wall's timeline ruler, oldest year on the left like the People page's ruler, and working the same way:
/// tap a year to bring its first portrait on the wall to the front, tap the current year to open its months (tap the current
/// month to close them). Drag along it to slide the wall through the years; rest on a year to open its months under
/// the finger, and keep dragging past their ends into the next year's months.
struct LivePortraitsRuler: View {
    let timeline: LivePortraitTimeline
    /// The front portrait's month key (yyyymm).
    let photoMonth: Int?
    /// Brings this portrait to the front of the wall.
    let show: (_ assetID: String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monthsOpen = false
    /// Where the open year's months start, kept while that year stays open.
    @State private var anchor: (year: Int, x: CGFloat)?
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

    private var photoYear: Int? { photoMonth.map { $0 / 100 } }
    private var openYear: Int? { monthsOpen ? photoYear : nil }
    private var openAnchor: CGFloat? { anchor.flatMap { $0.year == openYear ? $0.x : nil } }

    var body: some View {
        GeometryReader { geo in
            let layout = PeopleRulerLayout(years: timeline.years.map(\.id).reversed(), open: openYear, anchor: openAnchor,
                                           width: geo.size.width)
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
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: openAnchor)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(layout, width: geo.size.width))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap(at: $0.location.x, in: layout, width: geo.size.width) })
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to move. Drag to slide the wall through the years.")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
        .accessibilityAction(named: openYear == nil ? "Show months" : "Show years") {
            if openYear == nil, let photoYear { setOpen(photoYear, nil) } else { setOpen(nil, nil) }
        }
    }

    private func setOpen(_ year: Int?, _ x: CGFloat?) {
        anchor = year.flatMap { y in x.map { (y, $0) } }
        monthsOpen = year != nil
    }

    private func showYear(_ year: Int) {
        if let id = timeline.year(year)?.firstAssetID { show(id) }
    }

    private func showMonth(_ key: Int) {
        if let id = timeline.month(key)?.firstAssetID { show(id) }
    }

    // MARK: Ticks

    private var currentKind: PeopleRulerLayout.Kind? {
        guard let photoMonth else { return nil }
        return openYear == photoMonth / 100 ? .month(photoMonth) : .year(photoMonth / 100)
    }

    private func count(of kind: PeopleRulerLayout.Kind) -> Int {
        switch kind {
        case .year(let year): timeline.year(year)?.count ?? 0
        case .month(let key): timeline.month(key)?.count ?? 0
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
        Haptics.tick()
        switch tick.kind {
        case .year(let year):
            if openYear == nil, photoYear == year {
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
                    state.scrubbing = abs(value.translation.width) >= abs(value.translation.height)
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
                              photoYear == year else { return }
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
            if openYear != nil, let months = timeline.year(year)?.months,
               let entry = movingRight ? months.last : months.first {
                // Past the open year's end: carry on into this year's months, the month nearest the finger first
                // (the timeline's months are newest first; the ticks run January to December).
                Haptics.tick()
                let monthsWidth = layout.open.map { $0.upperBound - $0.lowerBound } ?? 0
                let slot = CGFloat(entry.id % 100 - 1)
                setOpen(year, x - monthsWidth * (slot + 0.5) / 12)
                showMonth(entry.id)
            } else if photoYear != year {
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
            return "\(LocalClock.string(date, .monthLongYear)), \(count(of: .month(photoMonth))) portraits"
        }
        let year = photoMonth / 100
        return "\(String(year)), \(count(of: .year(year))) portraits"
    }

    /// Increment moves to a later year (or month), as on the People ruler.
    private func step(_ direction: Int) {
        guard let photoMonth else { return }
        if openYear != nil {
            let keys = timeline.years.flatMap { $0.months.map(\.id) }.sorted()
            let next = direction > 0 ? keys.first { $0 > photoMonth } : keys.last { $0 < photoMonth }
            if let next { showMonth(next) }
        } else {
            let years = timeline.years.map(\.id).sorted()
            let year = photoMonth / 100
            let next = direction > 0 ? years.first { $0 > year } : years.last { $0 < year }
            if let next { showYear(next) }
        }
    }
}

import SwiftUI

/// Left-edge year tabs for All photos: one slim tab per year (newest on top), each a vertical gradient of its
/// 12 month colors. Drag along the column to fly through time; touch and hold a tab to pull out a panel of
/// its months and slide to one. The grid decides when the rail is visible (`visible`).
struct YearRailView: View {
    let rail: YearRail
    /// Month key (yyyymm) → photo count.
    let counts: [Int: Int]
    let palettes: MonthPaletteStore
    /// The month the grid is showing (yyyymm).
    let currentKey: Int?
    let visible: Bool
    /// Scroll the grid to this month (already resolved to a month with photos).
    let onLand: (Int) -> Void
    /// True while a finger is on the rail.
    var onTouching: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragY: CGFloat?
    @State private var startY: CGFloat = 0
    @State private var moved = false
    @State private var lastPosition: Double?
    @State private var lastKey: Int?
    @State private var panelYear: Int?
    @State private var panelMonth: Int?
    @State private var holdTask: Task<Void, Never>?
    /// True while the drag is live; unlike `onEnded`, it also resets when the system cancels the touch.
    @GestureState private var pressing = false

    private let hitWidth: CGFloat = 44
    private let holdDelay: Duration = .milliseconds(350)

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack(alignment: .topLeading) {
                RailTabs(rail: rail, counts: counts, colors: palettes.colors, activeYear: activeYear)
                    .equatable()
                    .frame(width: 44, height: h, alignment: .leading)
                    .allowsHitTesting(false)
                    .offset(x: visible ? 0 : (reduceMotion ? 0 : -44))
                    .opacity(visible ? 1 : 0)
                    .animation(reduceMotion ? Motion.fade : Motion.snappy, value: visible)

                // The only touch target: a 44 pt column at the leading edge, live only while the rail shows.
                Color.clear
                    .frame(width: hitWidth, height: h)
                    .contentShape(Rectangle())
                    .allowsHitTesting(visible)
                    .gesture(drag(height: h))
                    .onChange(of: pressing) { _, now in
                        // A cancelled touch never reaches onEnded: clear up after it (deferred, so a normal
                        // lift's onEnded always runs first).
                        guard !now else { return }
                        Task { @MainActor in if dragY != nil { endTouch() } }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Timeline")
                    .accessibilityValue(spokenValue)
                    .accessibilityAdjustableAction { direction in
                        guard let key = currentKey else { return }
                        let step = direction == .increment ? 1 : -1
                        if let next = rail.adjacent(to: key, by: step) { onLand(next) }
                    }

                if let y = dragY, panelYear == nil, let key = lensKey(height: h) {
                    lens(key: key)
                        .position(x: hitWidth + 10 + lensSize.width / 2, y: min(max(26, y), h - 26))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                if let year = panelYear {
                    panel(year: year, height: h)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
                }
            }
            .frame(width: g.size.width, height: h, alignment: .topLeading)
            .animation(reduceMotion ? Motion.fade : Motion.snappy, value: panelYear)
            .animation(Motion.fade, value: dragY == nil)
        }
    }

    // MARK: State

    /// The tab that sticks out: the one under the finger, else the grid's current year.
    private var activeYear: Int? {
        if let y = panelYear { return y }
        if dragY != nil, let k = lastKey { return k / 100 }
        return currentKey.map { $0 / 100 }
    }

    private var spokenValue: String {
        guard let k = currentKey else { return "" }
        return Self.longName(k)
    }

    private func lensKey(height h: CGFloat) -> Int? {
        guard let y = dragY else { return nil }
        return rail.bucketKey(at: Double(y / max(1, h)))
    }

    // MARK: Gesture

    private func drag(height h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($pressing) { _, p, _ in p = true }
            .onChanged { v in
                let y = min(max(0, v.location.y), h)
                if dragY == nil {
                    startY = y
                    moved = false
                    lastPosition = nil
                    onTouching(true)
                    startHold(at: y, height: h)
                }
                dragY = y
                if panelYear != nil {
                    updatePanelMonth(y: y, height: h)
                    return
                }
                if !moved, abs(y - startY) > 8 {
                    moved = true
                    holdTask?.cancel()
                }
                if moved { scrub(y: y, height: h) }
            }
            .onEnded { _ in
                holdTask?.cancel()
                if let year = panelYear {
                    if let m = panelMonth, let key = rail.bucketKey(for: .init(year: year, month: m)) { onLand(key) }
                } else if !moved, let key = rail.bucketKey(at: Double(startY / max(1, h))) {
                    Haptics.tap()
                    onLand(key)
                }
                endTouch()
            }
    }

    private func endTouch() {
        holdTask?.cancel()
        panelYear = nil
        panelMonth = nil
        dragY = nil
        lastPosition = nil
        lastKey = nil
        onTouching(false)
    }

    private func scrub(y: CGFloat, height h: CGFloat) {
        let p = Double(y / max(1, h))
        if let last = lastPosition {
            switch rail.crossing(from: last, to: p) {
            case .year: Haptics.firm()
            case .month: Haptics.tap()
            case .none: break
            }
        }
        lastPosition = p
        if let key = rail.bucketKey(at: p), key != lastKey {
            lastKey = key
            onLand(key)
        }
    }

    /// Holding still on a tab for a moment pulls its month panel out.
    private func startHold(at y: CGFloat, height h: CGFloat) {
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: holdDelay)
            guard !Task.isCancelled, !moved, let slot = rail.slot(at: Double(y / max(1, h))) else { return }
            Haptics.firm()
            panelMonth = slot.month
            panelYear = slot.year
        }
    }

    // MARK: Panel geometry

    private let panelWidth: CGFloat = 230
    private let panelPad: CGFloat = 8

    private func rowHeight(height h: CGFloat) -> CGFloat { min(30, max(18, (h - panelPad * 2) / 12)) }

    private func panelTop(year: Int, height h: CGFloat) -> CGFloat {
        let rowH = rowHeight(height: h)
        let panelH = rowH * 12 + panelPad * 2
        let mid = (rail.span(ofYear: year).map { ($0.lowerBound + $0.upperBound) / 2 } ?? 0.5) * Double(h)
        return min(max(0, CGFloat(mid) - panelH / 2), max(0, h - panelH))
    }

    private func updatePanelMonth(y: CGFloat, height h: CGFloat) {
        guard let year = panelYear else { return }
        let rowH = rowHeight(height: h)
        let idx = min(11, max(0, Int(floor((y - panelTop(year: year, height: h) - panelPad) / rowH))))
        let m = 12 - idx
        if m != panelMonth {
            panelMonth = m
            if (counts[year * 100 + m] ?? 0) > 0 { Haptics.tap() }
        }
    }

    // MARK: Pieces

    private let lensSize = CGSize(width: 132, height: 48)

    private func lens(key: Int) -> some View {
        let shape = Capsule()
        return Text(Self.shortName(key))
            .font(.headline.monospacedDigit())
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 2)
            .frame(width: lensSize.width, height: lensSize.height)
            .background {
                ZStack {
                    shape.fill(Color.black.opacity(0.55))
                    shape.fill(Self.gradient(palettes.colors[key]).opacity(0.85))
                }
            }
            .overlay { shape.strokeBorder(.white.opacity(0.28), lineWidth: 1) }
            .accessibilityHidden(true)
    }

    private func panel(year: Int, height h: CGFloat) -> some View {
        let rowH = rowHeight(height: h)
        let top = panelTop(year: year, height: h)
        let busiest = (1...12).map { counts[year * 100 + $0] ?? 0 }.max() ?? 0
        let barMax = panelWidth - panelPad * 2 - 34 - 44 - 12
        return VStack(spacing: 0) {
            ForEach((1...12).reversed(), id: \.self) { m in
                let key = year * 100 + m
                let n = counts[key] ?? 0
                let hot = busiest > 0 && n == busiest
                let on = panelMonth == m
                HStack(spacing: 6) {
                    Text(Calendar.current.shortMonthSymbols[m - 1])
                        .font(.caption.weight(on ? .bold : .medium))
                        .foregroundStyle(n > 0 ? Color.white : Color.white.opacity(0.35))
                        .frame(width: 34, alignment: .leading)
                    ZStack(alignment: .leading) {
                        if n > 0 {
                            Capsule()
                                .fill(hot ? AnyShapeStyle(Color.white) : AnyShapeStyle(Self.gradient(palettes.colors[key]).opacity(0.9)))
                                .frame(width: max(4, barMax * CGFloat(n) / CGFloat(max(1, busiest))), height: 12)
                        } else {
                            Capsule().fill(Color.white.opacity(0.08)).frame(width: 4, height: 12)
                        }
                    }
                    .frame(width: barMax, alignment: .leading)
                    Text(n.formatted())
                        .font(.caption2.monospacedDigit().weight(hot ? .bold : .regular))
                        .foregroundStyle(hot ? Color.white : Color.white.opacity(0.6))
                        .frame(width: 44, alignment: .trailing)
                }
                .padding(.horizontal, 8)
                .frame(height: rowH)
                .background { if on { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.18)) } }
            }
        }
        .padding(.vertical, panelPad)
        .padding(.horizontal, 0)
        .frame(width: panelWidth)
        .glass(cornerRadius: 20, fill: 0.16)
        .offset(x: hitWidth + 8, y: top)
        .accessibilityHidden(true)
    }

    // MARK: Helpers

    fileprivate static func gradient(_ hexes: [UInt32]?) -> LinearGradient {
        guard let hexes, let first = hexes.first else {
            return LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.2)], startPoint: .leading, endPoint: .trailing)
        }
        let stops = hexes.count > 1 ? hexes.map { Color(hex: $0) } : [Color(hex: first), Color(hex: first)]
        return LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
    }

    fileprivate static func shortName(_ key: Int) -> String {
        let m = key % 100
        guard (1...12).contains(m) else { return "" }
        return "\(Calendar.current.shortMonthSymbols[m - 1]) \(key / 100)"
    }

    fileprivate static func longName(_ key: Int) -> String {
        let m = key % 100
        guard (1...12).contains(m) else { return "" }
        return "\(Calendar.current.monthSymbols[m - 1]) \(key / 100)"
    }
}

/// The tab column. Equatable so a drag (which only moves the lens) never redraws the tabs.
private struct RailTabs: View, Equatable {
    let rail: YearRail
    let counts: [Int: Int]
    let colors: [Int: [UInt32]]
    let activeYear: Int?

    var body: some View {
        let busiest = max(1, counts.values.max() ?? 1)
        VStack(spacing: 0) {
            ForEach(rail.tabs, id: \.year) { tab in
                let active = tab.year == activeYear
                let width: CGFloat = active ? 44 : 32
                let shape = UnevenRoundedRectangle(bottomTrailingRadius: 8, topTrailingRadius: 8, style: .continuous)
                shape
                    .fill(LinearGradient(stops: stops(year: tab.year, busiest: busiest), startPoint: .top, endPoint: .bottom))
                    .overlay { shape.strokeBorder(.white.opacity(active ? 0.55 : 0.12), lineWidth: 1) }
                    .overlay(alignment: .leading) { label(tab.year, visible: active ? 44 : 22, width: width) }
                    .shadow(color: active ? .white.opacity(0.45) : .clear, radius: 8)
                    .frame(width: width)
                    .padding(.vertical, 0.5)
                    .frame(maxHeight: .infinity)
                    .offset(x: active ? 0 : -10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .zIndex(active ? 1 : 0)
            }
        }
        .accessibilityHidden(true)
    }

    /// December at the top of the tab, January at the bottom, like the rail's slots.
    private func stops(year: Int, busiest: Int) -> [Gradient.Stop] {
        (0..<12).map { i in
            let m = 12 - i
            let key = year * 100 + m
            let n = counts[key] ?? 0
            let color: Color
            if n == 0 {
                color = Color.white.opacity(0.05)
            } else if let first = colors[key]?.first {
                color = Color(hex: first).opacity(0.45 + 0.5 * min(1, Double(n) / Double(busiest)))
            } else {
                color = Color.white.opacity(0.12)
            }
            return Gradient.Stop(color: color, location: (Double(i) + 0.5) / 12)
        }
    }

    private func label(_ year: Int, visible: CGFloat, width: CGFloat) -> some View {
        Text(verbatim: "’" + String(format: "%02d", year % 100))
            .font(.system(size: 11, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1.5)
            .fixedSize()
            .rotationEffect(.degrees(-90))
            .frame(width: visible, height: 22)
            .padding(.leading, width - visible)
    }
}

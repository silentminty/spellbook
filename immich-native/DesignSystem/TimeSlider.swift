import SwiftUI

enum TimeScale: Int, Comparable {
    case years, months, days
    static func < (a: TimeScale, b: TimeScale) -> Bool { a.rawValue < b.rawValue }

    func label(_ d: Date) -> String {
        switch self {
        case .years: String(LocalClock.year(d))
        case .months: LocalClock.string(d, .monthYear)
        case .days: LocalClock.string(d, .weekdayDayMonth)
        }
    }
}

/// A labelled span drawn over the density bars (trips on Places).
struct TimeSliderMark: Identifiable {
    let id: String
    let start: Date
    let end: Date
    let label: String
    var highlighted = false
}

/// Shared time slider (People, Places, One impossible day, …): play button,
/// density bars, knob, year labels and the magnifier — lifting the thumb
/// while dragging changes the scale from years to months to days.
struct TimeSlider: View {
    let range: ClosedRange<Date>
    /// Relative density per equal slice of the range (any count of slices).
    let density: [Double]
    @Binding var value: Date
    var marks: [TimeSliderMark] = []
    var showsPlay = true
    @Binding var isPlaying: Bool
    /// Seconds for play to sweep the whole range.
    var playDuration: Double = 10
    var onScaleChange: (TimeScale) -> Void = { _ in }
    var onMarkTap: ((TimeSliderMark) -> Void)? = nil
    var labelFormat: (Date) -> String = { String(LocalClock.year($0)) }

    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: TimeScale = .years
    @State private var dragging = false
    @State private var anchorValue: Date = .distantPast
    @State private var anchorX: CGFloat = 0
    @State private var lift: CGFloat = 0
    @State private var lastMonth = 0
    @State private var fingerX: CGFloat = 0

    private var span: TimeInterval { max(1, range.upperBound.timeIntervalSince(range.lowerBound)) }

    var body: some View {
        HStack(spacing: 12) {
            if showsPlay {
                Button {
                    if !isPlaying, value >= range.upperBound.addingTimeInterval(-span * 0.01) { value = range.lowerBound }
                    isPlaying.toggle()
                    Haptics.tap()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(ambient.accent))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play through time")
            }
            GeometryReader { g in
                let w = g.size.width
                let f = CGFloat(value.timeIntervalSince(range.lowerBound) / span)
                ZStack(alignment: .topLeading) {
                    marksLayer(width: w)
                    bars(width: w, fraction: f)
                        .frame(height: 34)
                        .offset(y: marks.isEmpty ? 4 : 20)
                    yearLabels(width: w).offset(y: marks.isEmpty ? 44 : 60)
                    // Knob
                    Capsule()
                        .fill(.white)
                        .frame(width: dragging ? 6 : 4, height: 46)
                        .shadow(color: ambient.accent.opacity(0.9), radius: dragging ? 10 : 5)
                        .offset(x: min(max(0, f * w), w) - (dragging ? 3 : 2), y: marks.isEmpty ? -2 : 14)
                    if dragging {
                        lens(x: f * w, width: w)
                    }
                }
                .contentShape(Rectangle())
                .gesture(drag(width: w))
            }
            .frame(height: marks.isEmpty ? 64 : 80)
        }
        .task(id: isPlaying) { await play() }
        .accessibilityElement(children: .contain)
        .accessibilityValue(scale.label(value))
        .accessibilityAdjustableAction { dir in
            let step = span / 40
            value = clamp(value.addingTimeInterval(dir == .increment ? step : -step))
        }
    }

    // MARK: Drawing

    private func bars(width: CGFloat, fraction: CGFloat) -> some View {
        Canvas { ctx, size in
            guard !density.isEmpty else { return }
            let maxV = max(0.0001, density.max() ?? 1)
            let bw = size.width / CGFloat(density.count)
            for (i, v) in density.enumerated() {
                let h = max(1.5, CGFloat(v / maxV) * size.height)
                let x = CGFloat(i) * bw
                let rect = CGRect(x: x + bw * 0.12, y: size.height - h, width: max(1, bw * 0.76), height: h)
                let past = (x + bw / 2) / size.width <= fraction
                ctx.fill(Path(roundedRect: rect, cornerRadius: min(2, bw / 3)), with: .color(past ? ambient.accent : .white.opacity(0.35)))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func marksLayer(width: CGFloat) -> some View {
        ForEach(marks) { m in
            let x0 = CGFloat(m.start.timeIntervalSince(range.lowerBound) / span) * width
            let x1 = CGFloat(m.end.timeIntervalSince(range.lowerBound) / span) * width
            Button { onMarkTap?(m) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.label).font(.system(size: 10, weight: .bold)).lineLimit(1).fixedSize()
                    Capsule().frame(width: max(4, x1 - x0), height: 3)
                }
                .foregroundStyle(m.highlighted ? ambient.accent : .white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .offset(x: x0)
            .accessibilityLabel("Trip \(m.label)")
        }
    }

    private func yearLabels(width: CGFloat) -> some View {
        let y0 = LocalClock.year(range.lowerBound), y1 = LocalClock.year(range.upperBound)
        let years = Array(y0...max(y0, y1))
        let stride = max(1, years.count / max(1, Int(width / 44)))
        return ZStack(alignment: .topLeading) {
            ForEach(years.enumerated().filter { $0.offset % stride == 0 }.map(\.element), id: \.self) { y in
                let d = max(range.lowerBound, LocalClock.date(year: y))
                Text(verbatim: years.count == 1 ? labelFormat(range.lowerBound) : String(y))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Tokens.textSecondary)
                    .offset(x: CGFloat(d.timeIntervalSince(range.lowerBound) / span) * width)
            }
        }
        .accessibilityHidden(true)
    }

    private func lens(x: CGFloat, width: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(scale.label(value))
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
            if scale != .years {
                Text(scale == .months ? "months" : "days").font(.caption2.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glass(cornerRadius: 20, fill: 0.2)
        .fixedSize()
        .scaleEffect(scale == .years ? 1 : (scale == .months ? 1.12 : 1.24))
        .position(x: min(max(70, x), width - 70), y: -34 - min(lift, 140) * 0.35)
        .animation(Motion.snappy, value: scale)
        .transition(.scale(scale: 0.5).combined(with: .opacity))
    }

    // MARK: Interaction

    private func secondsPerPoint(_ s: TimeScale, width: CGFloat) -> TimeInterval {
        switch s {
        case .years: span / Double(max(1, width))
        case .months: min(span, 365 * 86400) / Double(max(1, width))
        case .days: min(span, 31 * 86400) / Double(max(1, width))
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !dragging {
                    dragging = true
                    isPlaying = false
                    // A tap/drag start jumps to the finger in the coarse scale.
                    value = clamp(range.lowerBound.addingTimeInterval(Double(v.startLocation.x / width) * span))
                    anchorValue = value
                    anchorX = v.startLocation.x
                    scale = .years
                    lastMonth = LocalClock.monthKey(value)
                }
                lift = max(0, -v.translation.height)
                let newScale: TimeScale = lift > 120 ? .days : (lift > 48 ? .months : .years)
                if newScale != scale {
                    // Re-anchor so the value stays under the finger as the scale changes.
                    anchorValue = value
                    anchorX = v.location.x
                    scale = newScale
                    onScaleChange(newScale)
                    Haptics.tick()
                }
                let dx = v.location.x - anchorX
                value = clamp(anchorValue.addingTimeInterval(Double(dx) * secondsPerPoint(scale, width: width)))
                let mk = LocalClock.monthKey(value)
                if mk != lastMonth { lastMonth = mk; if scale != .years { Haptics.tick() } }
            }
            .onEnded { _ in
                withAnimation(Motion.snappy) { dragging = false }
                lift = 0
                if scale != .years { scale = .years; onScaleChange(.years) }
            }
    }

    private func clamp(_ d: Date) -> Date { min(range.upperBound, max(range.lowerBound, d)) }

    private func play() async {
        guard isPlaying else { return }
        var last = Date()
        while isPlaying && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = Date()
            let dt = now.timeIntervalSince(last)
            last = now
            let next = value.addingTimeInterval(span * dt / max(1, playDuration))
            if next >= range.upperBound {
                value = range.upperBound
                isPlaying = false
                break
            }
            let before = LocalClock.year(value)
            value = next
            if LocalClock.year(value) != before { Haptics.tick() }
        }
    }
}

extension TimeSlider {
    /// Monthly counts across a range.
    static func monthlyDensity(_ dates: [Date], range: ClosedRange<Date>) -> [Double] {
        let cal = LocalClock.calendar
        let months = max(1, (cal.dateComponents([.month], from: LocalClock.startOfMonth(range.lowerBound), to: range.upperBound).month ?? 0) + 1)
        var out = [Double](repeating: 0, count: months)
        let start = LocalClock.startOfMonth(range.lowerBound)
        for d in dates {
            let m = cal.dateComponents([.month], from: start, to: d).month ?? 0
            if out.indices.contains(m) { out[m] += 1 }
        }
        return out
    }

    /// Weekly counts across a range.
    static func weeklyDensity(_ dates: [Date], range: ClosedRange<Date>) -> [Double] {
        let span = range.upperBound.timeIntervalSince(range.lowerBound)
        let weeks = max(1, Int(span / (7 * 86400)) + 1)
        var out = [Double](repeating: 0, count: weeks)
        for d in dates {
            let w = Int(d.timeIntervalSince(range.lowerBound) / (7 * 86400))
            if out.indices.contains(w) { out[w] += 1 }
        }
        return out
    }
}

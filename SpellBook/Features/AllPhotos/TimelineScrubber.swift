import SwiftUI

/// Right-edge scrubber: year ticks and a lens bubble with the month and year under the finger ("Mar 2024"),
/// a selection tick per month. Used by All photos and Trash.
struct TimelineScrubber: View {
    let buckets: [TimelineBucket]
    let currentBucketID: String?
    /// (bucket, fraction within bucket)
    let onScrub: (TimelineBucket, Double) -> Void
    /// True while a finger is dragging the scrubber.
    var onDragging: (Bool) -> Void = { _ in }
    /// The lens names only the year ("2024") instead of month and year, and a scrub lands on the top of the year. For grids that show whole years.
    var lensYearOnly = false

    @State private var dragY: CGFloat?
    @State private var lastBucket: String?
    /// The year last ticked with `lensYearOnly`, so the haptic follows what the lens shows.
    @State private var lastTickYear: Int?
    @State private var label = ""
    @Environment(Ambient.self) private var ambient

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let total = max(1, buckets.reduce(0) { $0 + $1.shownCount })
            let offsets = cumulative(total: total)
            let thumbY = min(max(22, dragY ?? thumbPosition(offsets: offsets, height: h)), h - 22)
            ZStack(alignment: .topTrailing) {
                // Year ticks
                ForEach(yearTicks(offsets: offsets, height: h), id: \.year) { t in
                    Text(verbatim: String(t.year))
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(dragY == nil ? 0.0 : 0.75))
                        .padding(.horizontal, 4)
                        .position(x: g.size.width - 26, y: t.y)
                }
                // Thumb
                Capsule()
                    .fill(dragY == nil ? Color.white.opacity(0.55) : ambient.accent)
                    .frame(width: dragY == nil ? 5 : 7, height: 44)
                    .position(x: g.size.width - 8, y: thumbY)
                    .animation(Motion.snappy, value: dragY == nil)
                // Lens bubble
                if let y = dragY {
                    Text(label)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .glassCapsule(fill: 0.18)
                        .fixedSize()
                        .position(x: g.size.width - 90, y: min(max(30, y), h - 30))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Only a touch that starts on the thumb scrubs (a 44 x 88 pt grab area around it); a tap anywhere else on the
            // edge reaches the photo under it. A drag keeps going once it has started, wherever the thumb moves.
            .contentShape(Rectangle().size(width: 44, height: 88).offset(x: g.size.width - 44, y: thumbY - 44))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let y = min(max(0, v.location.y), h)
                        if dragY == nil { onDragging(true) }
                        dragY = y
                        scrub(y: y, height: h, offsets: offsets, total: total)
                    }
                    .onEnded { _ in
                        withAnimation(Motion.snappy) { dragY = nil }
                        lastBucket = nil
                        lastTickYear = nil
                        onDragging(false)
                    }
            )
            .animation(Motion.snappy, value: dragY != nil)
        }
        .frame(width: 140)
        .accessibilityElement()
        .accessibilityLabel("Timeline scrubber")
        .accessibilityValue(currentLabel)
        .accessibilityAdjustableAction { dir in
            guard let i = buckets.firstIndex(where: { $0.id == currentBucketID }) else { return }
            let next = dir == .increment ? min(buckets.count - 1, i + 1) : max(0, i - 1)
            onScrub(buckets[next], 0)
        }
    }

    private var currentLabel: String {
        guard let b = buckets.first(where: { $0.id == currentBucketID }) else { return "" }
        return LocalClock.string(b.date, .monthLongYear)
    }

    private func cumulative(total: Int) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(buckets.count)
        var acc = 0
        for b in buckets {
            out.append(Double(acc) / Double(total))
            acc += b.shownCount
        }
        return out
    }

    private func thumbPosition(offsets: [Double], height: CGFloat) -> CGFloat {
        guard let i = buckets.firstIndex(where: { $0.id == currentBucketID }) else { return 22 }
        return CGFloat(offsets[i]) * height
    }

    private struct Tick { let year: Int; let y: CGFloat }

    private func yearTicks(offsets: [Double], height: CGFloat) -> [Tick] {
        var ticks: [Tick] = []
        var lastYear: Int?
        var lastY: CGFloat = -100
        for (i, b) in buckets.enumerated() where b.year != lastYear {
            lastYear = b.year
            let y = CGFloat(offsets[i]) * height + 8
            if y - lastY >= 18 { ticks.append(Tick(year: b.year, y: y)); lastY = y }
        }
        return ticks
    }

    private func scrub(y: CGFloat, height: CGFloat, offsets: [Double], total: Int) {
        guard !buckets.isEmpty else { return }
        let f = Double(y / max(1, height))
        var i = 0
        while i + 1 < offsets.count && offsets[i + 1] <= f { i += 1 }
        // With a year-only lens, anywhere in a year lands on its top (the newest month, where its year word is),
        // whichever way the finger came in. Buckets run newest first, so that is the year's first bucket.
        if lensYearOnly {
            let year = buckets[i].year
            while i > 0 && buckets[i - 1].year == year { i -= 1 }
        }
        let b = buckets[i]
        let span = (i + 1 < offsets.count ? offsets[i + 1] : 1) - offsets[i]
        let within = lensYearOnly ? 0 : (span > 0 ? min(1, max(0, (f - offsets[i]) / span)) : 0)
        label = LocalClock.string(b.date, lensYearOnly ? .year : .monthYear)
        if b.id != lastBucket {
            if !lensYearOnly || b.year != lastTickYear { Haptics.tick() }
            lastTickYear = b.year
            lastBucket = b.id
            onScrub(b, within)
        }
    }
}

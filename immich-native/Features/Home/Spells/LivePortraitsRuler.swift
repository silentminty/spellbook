import SwiftUI

/// The gallery wall's month strip: a tick for every month with portraits slides under a fixed center marker, with the
/// front month ("Jul 2024") above it. Scrolling the wall slides the strip along with it. Dragging or flinging the strip
/// slides the wall; both follow the finger, so later months come in from the right. A tap brings the month under it to
/// the marker.
struct LivePortraitsRuler: View {
    let map: LivePortraitScrubMap
    let state: GalleryWallState

    private var rulerX: CGFloat { map.rulerX(atWallX: state.centerX) }

    var body: some View {
        MonthStrip(ticks: map.runs.map { MonthStripTick(month: $0.month, x: $0.rulerX, startsYear: $0.startsYear) },
                   end: map.endRulerX, position: rulerX, label: label,
                   detent: { x in map.runIndex(atRulerX: x).map { map.runs[$0].month / 100 } },
                   drag: { scrub($0, false) },
                   release: { current, rest in if abs(rest - current) > 1 { scrub(rest, true) } },
                   tap: tap)
            .accessibilityLabel("Timeline")
            .accessibilityHint("Swipe up or down to move a month. Drag to slide the wall.")
            .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func label(at x: CGFloat) -> String {
        guard let index = map.runIndex(atRulerX: x) else { return "" }
        let key = map.runs[index].month
        return LocalClock.string(LocalClock.date(year: key / 100, month: key % 100), .monthYear)
    }

    private func scrub(_ rulerX: CGFloat, _ animated: Bool) {
        state.scrubTarget = GalleryWallScrubTarget(wallX: map.wallX(atRulerX: rulerX), animated: animated)
    }

    /// Brings the month under the tap to the marker.
    private func tap(at x: CGFloat) {
        let x = min(max(x, 0), map.endRulerX) + LivePortraitScrubMap.slot / 2
        guard let index = map.runIndex(atRulerX: x) else { return }
        Haptics.tick()
        scrub(map.runs[index].rulerX, true)
    }

    /// Increment moves a month later.
    private func step(_ direction: Int) {
        guard let index = map.runIndex(atRulerX: rulerX) else { return }
        let next = index + direction
        guard map.runs.indices.contains(next) else { return }
        scrub(map.runs[next].rulerX, false)
    }
}

import SwiftUI

/// Spin: three reels (year, month, day) that spin and land on a random day with photos,
/// then open the Viewer there. Under Reduce Motion the reels land at once.
struct SpinCard: View {
    let size: SpellTileSize
    let preview: Spells.SpinDay?
    let yearRange: ClosedRange<Int>
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var year = 0
    @State private var month = 1
    @State private var day = 1
    @State private var spinning = false
    @State private var spinTask: Task<Void, Never>?
    @State private var lastTick = Date.distantPast

    private var months: [String] { LocalClock.calendar.shortMonthSymbols }
    private var years: [Int] { Array(yearRange) }

    var body: some View {
        Button(action: spin) {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    VStack(alignment: .leading, spacing: 10) {
                        titleBlock.padding(.top, size.chipClearance)
                        Spacer(minLength: 0)
                        reels(width: 88, height: 80, spacing: 8, big: true).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                case .wide:
                    HStack(spacing: 12) {
                        titleBlock
                        Spacer(minLength: 0)
                        reels(width: 54, height: 62, spacing: 6)
                    }
                    .padding(.leading, 18).padding(.trailing, 14)
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        titleBlock
                        Spacer(minLength: 6)
                        reels(width: 40, height: 56, spacing: 4).frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(spinning)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Spin: land on a random day")
        .accessibilityAddTraits(.isButton)
        .onAppear { if year == 0 { show(preview) } }
        .onDisappear { spinTask?.cancel(); spinning = false }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Spin").font(.headline.weight(.heavy)).foregroundStyle(.white)
            Text("Land on a random day").font(.footnote).foregroundStyle(Tokens.textSecondary)
                .lineLimit(size == .wide ? 2 : 1).minimumScaleFactor(0.8)
        }
    }

    private func reels(width: CGFloat, height: CGFloat, spacing: CGFloat, big: Bool = false) -> some View {
        HStack(spacing: spacing) {
            Reel(items: years.map(String.init), index: years.firstIndex(of: year) ?? 0, width: width, height: height, big: big)
            Reel(items: months, index: month - 1, width: width, height: height, big: big)
            Reel(items: (1...31).map(String.init), index: day - 1, width: width, height: height, big: big)
        }
    }

    private func show(_ d: Spells.SpinDay?) {
        let date = d?.date ?? LocalClock.calendar.startOfDay(for: SpellDeckView.today())
        let c = LocalClock.calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? yearRange.upperBound
        month = c.month ?? 1
        day = c.day ?? 1
    }

    private func spin() {
        // Pick from the whole library as it is now, so the landing day always has photos.
        guard let target = Spells.spinDay(session.library.assets), let first = target.assets.first else { return }
        let c = LocalClock.calendar.dateComponents([.year, .month, .day], from: target.date)
        let ty = c.year ?? year, tm = c.month ?? 1, td = c.day ?? 1
        let open = { router.openViewer(first, in: session.library.assets, followsTimeline: true) }
        Haptics.tap()
        if reduceMotion {
            year = ty; month = tm; day = td
            open()
            return
        }
        spinning = true
        spinTask = Task { @MainActor in
            // Each reel runs a few laps then decelerates onto its target; they stop one after another.
            async let y: Void = run(count: years.count, from: years.firstIndex(of: year) ?? 0, to: years.firstIndex(of: ty) ?? 0, laps: 2) { year = years[$0] }
            async let m: Void = run(count: 12, from: month - 1, to: tm - 1, laps: 3) { month = $0 + 1 }
            async let d: Void = run(count: 31, from: day - 1, to: td - 1, laps: 4) { day = $0 + 1 }
            _ = await (y, m, d)
            guard !Task.isCancelled else { return }
            Haptics.success()
            try? await Task.sleep(for: .milliseconds(450))
            spinning = false
            if !Task.isCancelled { open() }
        }
    }

    /// Steps a reel from `from` round `laps` times to `to`, slowing as it goes.
    private func run(count: Int, from: Int, to: Int, laps: Int, set: @MainActor (Int) -> Void) async {
        guard count > 0 else { return }
        let steps = laps * count + ((to - from) % count + count) % count
        for s in 1...max(1, steps) {
            if Task.isCancelled { return }
            let remaining = steps - s
            let delay = 0.045 + 0.16 * pow(1 - Double(remaining) / Double(max(1, steps)), 4)   // 45 ms → ~200 ms
            withAnimation(.easeOut(duration: min(0.12, delay))) { set((from + s) % count) }
            tick()
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// A light tick per step, at most one every 55 ms so three reels don't buzz.
    private func tick() {
        let now = Date()
        guard now.timeIntervalSince(lastTick) > 0.055 else { return }
        lastTick = now
        Haptics.tick()
    }
}

/// One reel: the current value with its neighbors above and below, dimmed.
private struct Reel: View {
    let items: [String]
    let index: Int
    var width: CGFloat = 54
    var height: CGFloat = 62
    /// The large tile's reels use bigger type.
    var big = false

    var body: some View {
        VStack(spacing: 2) {
            Text(item(index - 1)).font(big ? .footnote : .caption2).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
            Text(item(index)).font((big ? Font.title2 : .headline).weight(.heavy)).foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(item(index + 1)).font(big ? .footnote : .caption2).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
        }
        .tabular()
        .lineLimit(1).minimumScaleFactor(0.6)
        // The reel is a fixed-size picture, so its type stays at the default sizes.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(width: width, height: height)
        .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func item(_ i: Int) -> String {
        guard !items.isEmpty else { return "" }
        return items[((i % items.count) + items.count) % items.count]
    }
}

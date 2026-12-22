import SwiftUI

/// The All photos jump list: a full-screen dark glass overlay with one row of 12 colored squares per year.
/// Tap a square, or drag along a row and lift, to land on that month in Months.
struct JumpListView: View {
    let list: JumpList
    /// Month key → colors; months without an entry draw a faint neutral.
    let colors: [Int: [UInt32]]
    /// This month (key yyyymm) and the one the grid was showing get a ring.
    let today: Int
    let current: Int?
    var bottomInset: CGFloat = 130
    let onJump: (Int) -> Void
    /// Pinch in: back to Years.
    let onYears: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var opened = false

    private let labelWidth: CGFloat = 40
    private let gap: CGFloat = 4

    var body: some View {
        ZStack {
            backdrop
            VStack(alignment: .leading, spacing: 0) {
                topRow
                Text("jump to")
                    .font(.system(size: 84, weight: .thin))
                    .tracking(-4)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                Text("Each month wears the color of its photos. Brighter months have more.")
                    .font(.subheadline)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                initials
                    .padding(.top, 18).padding(.bottom, 6)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(list.years.enumerated()), id: \.element.year) { i, year in
                            YearRow(year: year, colors: colors, today: today, current: current, labelWidth: labelWidth, gap: gap,
                                    onJump: onJump)
                                .opacity(opened ? 1 : 0)
                                .offset(y: opened || reduceMotion ? 0 : 18)
                                .animation(reduceMotion ? Motion.fade : Motion.spring.delay(Double(min(i, 14)) * 0.035), value: opened)
                        }
                        chips.padding(.top, 14)
                    }
                    .padding(.bottom, bottomInset)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
        .accessibilityAddTraits(.isModal)
        .simultaneousGesture(
            MagnifyGesture().onEnded { v in
                if v.magnification > 1.15, case .level? = ZoomStep.after(.in, at: .jumpList) { onYears() }   // fingers apart: the reverse of the pinch that opened it
            }
        )
        .onAppear { opened = true }
    }

    private var backdrop: some View {
        Rectangle()
            .fill(reduceTransparency ? AnyShapeStyle(Tokens.solidGlass) : AnyShapeStyle(.ultraThinMaterial))
            .overlay(Color.black.opacity(reduceTransparency ? 0 : 0.58))
            .ignoresSafeArea()
    }

    private var topRow: some View {
        HStack {
            Text(summary).capsLabel().tabular()
            Spacer()
            Button("Done", action: onClose).buttonStyle(GlassPillStyle())
        }
    }

    /// "11 YEARS · 132 MONTHS"
    private var summary: String {
        let y = list.yearsWithPhotos, m = list.totalMonths
        return "\(y) \(y == 1 ? "year" : "years") · \(m) \(m == 1 ? "month" : "months")"
    }

    private var initials: some View {
        HStack(spacing: gap) {
            Color.clear.frame(width: labelWidth, height: 1)
            ForEach(Array("JFMAMJJASOND".enumerated()), id: \.offset) { _, c in
                Text(String(c))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var chips: some View {
        let items = list.chips(today: SpellDeckView.today())
        if !items.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chipButtons(items) }
                VStack(alignment: .leading, spacing: 8) { chipButtons(items) }
            }
        }
    }

    @ViewBuilder private func chipButtons(_ items: [(chip: JumpList.Chip, key: Int)]) -> some View {
        ForEach(items, id: \.chip) { item in
            Button(item.chip.title) { onJump(item.key) }
                .buttonStyle(GlassPillStyle())
                .lineLimit(1)
        }
    }
}

/// One year: its label and 12 squares. The whole row is a single VoiceOver element (adjustable: swipe
/// up/down moves the month, double tap jumps), so the squares are not elements of their own.
private struct YearRow: View {
    let year: JumpList.Year
    let colors: [Int: [UInt32]]
    let today: Int
    let current: Int?
    let labelWidth: CGFloat
    let gap: CGFloat
    let onJump: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Month under the finger while scrubbing.
    @State private var active: Int?
    /// Month VoiceOver is on.
    @State private var spoken: Int?
    @State private var width: CGFloat = 1

    private var hasPhotos: Bool { year.count > 0 }

    var body: some View {
        HStack(spacing: gap) {
            Text(String(year.year))
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(hasPhotos ? Tokens.textPrimary : Tokens.textSecondary.opacity(0.6))
                .frame(width: labelWidth, alignment: .leading)
            HStack(spacing: gap) {
                ForEach(year.months, id: \.month) { m in square(m) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        }
        .padding(.vertical, 8)                 // 28 pt squares in a 44 pt row
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { tap in
            // The year label jumps to the top of that year in the grid: its newest month with photos.
            if tap.location.x < labelWidth {
                if let newest = year.months.last(where: \.enabled) { onJump(newest.key) }
                return
            }
            let m = year.month(atFraction: (tap.location.x - labelWidth - gap) / width)
            if tap.location.x >= labelWidth, year.months[m - 1].enabled { onJump(year.months[m - 1].key) }
        })
        .gesture(SidewaysPan(onChanged: scrub(at:), onEnded: endScrub(landing:)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hasPhotos ? "\(year.year), \(year.count.formatted()) \(year.count == 1 ? "photo" : "photos")" : "\(year.year), no photos")
        .accessibilityValue(hasPhotos ? year.spoken(month: focusMonth) : "")
        .accessibilityAdjustableAction { direction in
            guard hasPhotos else { return }
            switch direction {
            case .increment: spoken = year.step(from: focusMonth, by: 1)
            case .decrement: spoken = year.step(from: focusMonth, by: -1)
            @unknown default: break
            }
        }
        .accessibilityAction { if hasPhotos { onJump(year.months[focusMonth - 1].key) } }
    }

    private var focusMonth: Int {
        year.startMonth(preferring: spoken ?? (current.flatMap { $0 / 100 == year.year ? $0 % 100 : nil }))
    }

    /// Dragging along the row: the square under the finger grows, a light tap per month, lift to land.
    /// The pan only starts on a sideways drag (`SidewaysPan`), so a vertical drag still scrolls the list.
    private func scrub(at location: CGPoint) {
        let m = year.month(atFraction: (location.x - labelWidth - gap) / width)
        if m != active, year.months[m - 1].enabled {
            active = m
            Haptics.tap()
        }
    }

    private func endScrub(landing: Bool) {
        let landed = landing ? active : nil
        active = nil
        if let landed { onJump(year.months[landed - 1].key) }
    }

    private func square(_ m: JumpList.Month) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let ringed = m.key == today || m.key == current
        let grown = active == m.month
        return shape
            .fill(fill(m))
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .overlay { if ringed { shape.strokeBorder(.white, lineWidth: 2) } }
            .shadow(color: ringed ? .white.opacity(0.55) : .clear, radius: 6)
            .scaleEffect(grown ? 1.2 : 1)
            .zIndex(grown ? 1 : 0)
            .animation(reduceMotion ? nil : Motion.snappy, value: grown)
    }

    /// The month's color at its brightness; a faint neutral until the color is known; fainter still when empty.
    private func fill(_ m: JumpList.Month) -> AnyShapeStyle {
        guard m.enabled else { return AnyShapeStyle(Color.white.opacity(0.05)) }
        guard let hexes = colors[m.key], let first = hexes.first else { return AnyShapeStyle(Color.white.opacity(0.08)) }
        let stops = hexes.count > 1 ? hexes.map { Color(hex: $0) } : [Color(hex: first), Color(hex: first)]
        return AnyShapeStyle(LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing).opacity(m.displayBrightness))
    }
}

/// A pan that begins only when the finger first moves more sideways than up or down. A SwiftUI
/// `DragGesture` on a row inside a `ScrollView` also claims vertical drags, so the list could not scroll;
/// this one fails on a vertical drag and leaves it to the scroll view.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    /// Finger location in the row's own coordinates.
    let onChanged: (CGPoint) -> Void
    /// True when the finger lifted; false when the system cancelled the pan.
    let onEnded: (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChanged(context.converter.localLocation)
        case .ended: onEnded(true)
        case .cancelled, .failed: onEnded(false)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}

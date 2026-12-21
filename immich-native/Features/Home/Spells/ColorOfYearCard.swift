import SwiftUI

/// Color of your year: one bar per month, colored from that month's photos.
/// Tap a bar for that month in All photos; tap anywhere else for the newest month with photos.
struct ColorOfYearCard: View {
    let size: SpellTileSize
    let months: [Spells.MonthGroup]            // 12, January first
    let colors: [Int: [Color]]
    let today: Date
    @Environment(Router.self) private var router

    private var year: Int { LocalClock.year(today) }
    private var firstMonth: Int? { months.first { !$0.assets.isEmpty }?.month }
    private var lastMonth: Int? { months.last { !$0.assets.isEmpty }?.month }
    private var subtitle: String {
        guard let f = firstMonth, f > 1 else { return String(year) }
        return "Since \(LocalClock.calendar.shortMonthSymbols[f - 1])"
    }

    var body: some View {
        SpellCardShell(size: size) {
            VStack(alignment: .leading, spacing: size == .small ? 6 : 10) {
                if size == .small {
                    Text("Color of your year").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.85)
                    Text(subtitle).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Color of your year").font(.headline.weight(.heavy)).foregroundStyle(.white)
                        Spacer()
                        Text(subtitle).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
                    }
                    // The chip sits top-leading on the large tile.
                    .padding(.top, size.chipClearance)
                }
                if size == .small { Spacer(minLength: 0) }
                bars
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        .onTapGesture { if let m = lastMonth { open(m) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Color of your year, \(subtitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let m = lastMonth { open(m) } }
        .accessibilityActions {
            ForEach(months.filter { !$0.assets.isEmpty }, id: \.month) { m in
                Button("Open \(LocalClock.string(LocalClock.date(year: year, month: m.month), .monthLong))") { open(m.month) }
            }
        }
    }

    /// One bar per month. Wide: short bars with initials; large: taller; small: thin bars, no initials.
    private var bars: some View {
        let showInitials = size == .large
        return HStack(spacing: size == .small ? 2 : 4) {
            ForEach(months, id: \.month) { m in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: size == .small ? 3 : 8, style: .continuous)
                        .fill(fill(m))
                        .frame(height: barHeight)
                    if showInitials {
                        Text(initial(m.month)).font(.caption2.weight(.bold))
                            .foregroundStyle(Color.white.opacity(m.assets.isEmpty ? 0.35 : 0.8))
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { if !m.assets.isEmpty { open(m.month) } }
                .bloom(index: m.month - 1, step: 0.04)
            }
        }
    }

    private var barHeight: CGFloat {
        switch size {
        case .large: 92
        case .wide: 34
        case .small: 48
        }
    }

    private func fill(_ m: Spells.MonthGroup) -> AnyShapeStyle {
        guard !m.assets.isEmpty else { return AnyShapeStyle(Color.white.opacity(0.05)) }
        return AnyShapeStyle(LinearGradient(colors: Array((colors[m.month] ?? SpellDeckData.neutral).prefix(3)), startPoint: .top, endPoint: .bottom))
    }

    private func initial(_ month: Int) -> String {
        LocalClock.calendar.veryShortMonthSymbols[month - 1]
    }

    private func open(_ month: Int) {
        Haptics.tap()
        router.allPhotosMonth = LocalClock.date(year: year, month: month)
        router.go(.allPhotos)
    }
}

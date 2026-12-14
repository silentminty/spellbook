import SwiftUI

/// Colour of your year: one bar per month, coloured from that month's photos.
/// Tap a bar for that month in All photos; tap anywhere else for the newest month with photos.
struct ColourOfYearCard: View {
    let months: [Spells.MonthGroup]            // 12, January first
    let colours: [Int: [Color]]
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
        SpellCardShell(height: 132) {
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Colour of your year").font(.headline.weight(.heavy)).foregroundStyle(.white)
                    Spacer()
                    Text(subtitle).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
                }
                HStack(spacing: 4) {
                    ForEach(months, id: \.month) { m in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(fill(m))
                                .frame(height: 52)
                            Text(initial(m.month)).font(.caption2.weight(.bold))
                                .foregroundStyle(Color.white.opacity(m.assets.isEmpty ? 0.35 : 0.8))
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { if !m.assets.isEmpty { open(m.month) } }
                        .bloom(index: m.month - 1, step: 0.04)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        .onTapGesture { if let m = lastMonth { open(m) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colour of your year, \(subtitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let m = lastMonth { open(m) } }
        .accessibilityActions {
            ForEach(months.filter { !$0.assets.isEmpty }, id: \.month) { m in
                Button("Open \(LocalClock.string(LocalClock.date(year: year, month: m.month), .monthLong))") { open(m.month) }
            }
        }
    }

    private func fill(_ m: Spells.MonthGroup) -> AnyShapeStyle {
        guard !m.assets.isEmpty else { return AnyShapeStyle(Color.white.opacity(0.05)) }
        return AnyShapeStyle(LinearGradient(colors: Array((colours[m.month] ?? SpellDeckData.neutral).prefix(3)), startPoint: .top, endPoint: .bottom))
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

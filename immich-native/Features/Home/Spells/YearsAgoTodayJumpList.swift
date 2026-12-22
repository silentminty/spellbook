import SwiftUI

nonisolated struct YearsAgoTodayJumpRow: Identifiable, Sendable {
    let year: Int
    let count: Int
    let colors: [UInt32]

    var id: Int { year }

    init(_ section: Spells.YearsAgoTodayPage.Section) {
        year = section.year
        count = section.assets.count
        colors = MonthColors.hexes(section.assets)
    }
}

/// The All photos jump list's dark glass, with one color strip for each day on this page.
struct YearsAgoTodayJumpList: View {
    let rows: [YearsAgoTodayJumpRow]
    let current: Int?
    let onJump: (Int) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var opened = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(reduceTransparency ? AnyShapeStyle(Tokens.solidGlass) : AnyShapeStyle(.ultraThinMaterial))
                .overlay(Color.black.opacity(reduceTransparency ? 0 : 0.58))
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(SpellSubtitle.yearsAgo(years: rows.count, photos: rows.reduce(0) { $0 + $1.count }))
                        .capsLabel().tabular()
                    Spacer()
                    Button("Done", action: onClose).buttonStyle(GlassPillStyle())
                }
                Text("jump to")
                    .font(.system(size: 84, weight: .thin))
                    .tracking(-4)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(Tokens.textPrimary)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            yearButton(row)
                                .opacity(opened || reduceMotion ? 1 : 0)
                                .offset(y: opened || reduceMotion ? 0 : 18)
                                .animation(reduceMotion ? nil : Motion.spring.delay(Double(min(index, 14)) * 0.035), value: opened)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
        .onAppear { opened = true }
    }

    private func yearButton(_ row: YearsAgoTodayJumpRow) -> some View {
        let selected = row.year == current
        let count = SpellSubtitle.photoCount(row.count)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let colors = row.colors.map { Color(hex: $0) }
        return Button { onJump(row.year) } label: {
            HStack(spacing: 8) {
                Text(verbatim: String(row.year))
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Tokens.textPrimary)
                    .frame(minWidth: 40, alignment: .leading)
                shape
                    .fill(LinearGradient(colors: colors.count == 1 ? colors + colors : colors,
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 28)
                    .overlay { if selected { shape.strokeBorder(.white, lineWidth: 2) } }
                    .shadow(color: selected ? .white.opacity(0.55) : .clear, radius: 6)
                Text(count)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Tokens.textSecondary)
                    .monospacedDigit()
            }
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.year), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

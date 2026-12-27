import SwiftUI

nonisolated struct PhotoSectionJumpRow: Identifiable, Sendable {
    let id: Int
    let title: String
    let count: Int
    let colors: [UInt32]

    init(_ section: Spells.YearsAgoTodayPage.Section) {
        self.init(id: section.year, title: String(section.year), assets: section.assets)
    }

    init(id: Int, title: String, assets: [Asset]) {
        self.id = id
        self.title = title
        count = assets.count
        colors = MonthColors.hexes(assets)
    }
}

/// The All photos jump list's dark glass, with one color strip per section.
struct PhotoSectionJumpList: View {
    let rows: [PhotoSectionJumpRow]
    let subtitle: String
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
                    Text(subtitle)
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
                            sectionButton(row)
                                .opacity(opened || reduceMotion ? 1 : 0)
                                .offset(y: opened || reduceMotion ? 0 : 18)
                                .animation(
                                    reduceMotion ? nil : Motion.spring.delay(Double(min(index, 14)) * 0.035),
                                    value: opened)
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

    private func sectionButton(_ row: PhotoSectionJumpRow) -> some View {
        let selected = row.id == current
        let count = SpellSubtitle.photoCount(row.count)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let colors = row.colors.map { Color(hex: $0) }
        return Button {
            onJump(row.id)
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: row.title)
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Tokens.textPrimary)
                    .frame(minWidth: 40, alignment: .leading)
                shape
                    .fill(
                        LinearGradient(
                            colors: colors.count == 1 ? colors + colors : colors,
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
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
        .accessibilityLabel("\(row.title), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

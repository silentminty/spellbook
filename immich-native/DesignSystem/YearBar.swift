import SwiftUI

/// The years of a long page, between its two round buttons. A tap goes to a year; the current one stays in view.
struct YearBar: View {
    let years: [Int]
    let current: Int?
    let pick: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(years, id: \.self) { year in
                        let selected = current == year
                        Button { pick(year) } label: {
                            Text(verbatim: "’" + String(String(year).suffix(2)))
                                .font(.subheadline.bold()).monospacedDigit()
                                .foregroundStyle(selected ? Color(hex: 0x14101C) : .white)
                                .frame(minWidth: 64, minHeight: 44)
                                .background { if selected { Capsule().fill(.white) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: String(year)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(year)
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: CGFloat(years.count) * 66 + 8, minHeight: 48)
            .clipShape(Capsule()).barGlass(Capsule())
            .onChange(of: current) { _, year in
                withAnimation(reduceMotion ? nil : Motion.snappy) { bar.scrollTo(year, anchor: .center) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

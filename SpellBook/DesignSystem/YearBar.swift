import SwiftUI

/// The years of a list, between its two round buttons, oldest on the left. A tap goes to a year; the current one stays
/// in view. Shared by all trips, Wide world's places and Saved days.
struct YearBar: View {
    let years: [Int]
    let current: Int?
    /// The text on the current year's white capsule.
    var ink = Color(hex: 0x14101C)
    /// At least this much for each year; wider where the bar has the room.
    var yearWidth: CGFloat = 50
    let pick: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(years.sorted(), id: \.self) { year in
                        let selected = current == year
                        Button {
                            Haptics.tick()
                            pick(year)
                        } label: {
                            Text(verbatim: "’" + String(String(year).suffix(2)))
                                .font(.subheadline.weight(.heavy)).monospacedDigit()
                                .foregroundStyle(selected ? ink : .white)
                                .frame(minWidth: yearWidth, minHeight: Tokens.tapTarget)
                                .background { if selected { Capsule().fill(.white.opacity(0.92)) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: String(year)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(year)
                    }
                }
                .padding(.horizontal, 6)
                .containerRelativeFrame(.horizontal, alignment: .center) { length, _ in
                    max(length, CGFloat(years.count) * yearWidth + 12)
                }
            }
            .scrollIndicators(.hidden)
            // The lists open at the newest year.
            .defaultScrollAnchor(.trailing)
            .frame(height: DialStyle.height)
            .clipShape(Capsule())
            .barGlass(Capsule())
            .onAppear { bar.scrollTo(current, anchor: .center) }
            .onChange(of: current) { _, year in
                withAnimation(reduceMotion ? nil : Motion.snappy) { bar.scrollTo(year, anchor: .center) }
            }
        }
    }
}
